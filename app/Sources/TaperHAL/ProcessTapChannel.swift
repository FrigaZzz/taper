import Foundation
import CoreAudio
import CTaperDSP
import TaperDomain

/// Real-time Core Audio Process Tap channel.
///
/// Invariants:
/// - `muteBehavior = .mutedWhenTapped` & `isPrivate = true` (crash-safe audio recovery)
/// - All HAL start/stop/teardown runs strictly on `controlQueue`
/// - Exact reverse teardown order: Stop -> DestroyIOProc -> DestroyAggregate -> DestroyTap
/// - Unity Bypass tears down the tap completely when gain == 1.0, unmuted, un-ducked, default output
@available(macOS 14.2, *)
public final class ProcessTapChannel: ProcessTapPort, @unchecked Sendable {
    public let bundleID: String

    private let controlQueue = DispatchQueue(label: "io.taper.tap-control", qos: .userInitiated)
    private let dspState: UnsafeMutablePointer<TaperDSPState>

    private var tapID: AudioObjectID = kAudioObjectUnknown
    private var aggregateDeviceID: AudioObjectID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private var activeProcessObjects: [UInt32] = []
    private var activeDeviceUID: String?
    private var tapDescription: CATapDescription?
    private var lastSpec: TapUpdateSpec?

    // Read from the main thread at meter rate: guarded by a lock, NOT controlQueue.sync,
    // so the UI never waits behind a slow HAL call (tap start can take 100+ ms).
    private let stateLock = NSLock()
    private var _lifecycleState: TapLifecycleState = .idle
    private var _sampleRate: Double = 48000.0

    public init(bundleID: String) {
        self.bundleID = bundleID
        self.dspState = UnsafeMutablePointer<TaperDSPState>.allocate(capacity: 1)
        taper_dsp_init(dspState, 48000.0, 150.0, 600.0)
    }

    deinit {
        stopSync()
        dspState.deallocate()
    }

    public var lifecycleState: TapLifecycleState {
        stateLock.withLock { _lifecycleState }
    }

    private var sampleRate: Double {
        stateLock.withLock { _sampleRate }
    }

    private func setLifecycle(_ state: TapLifecycleState) {
        stateLock.withLock { _lifecycleState = state }
    }

    public func consumePeakLevel() -> Float {
        taper_dsp_consume_peak(dspState)
    }

    public func signalStatus() -> TapSignalStatus {
        guard lifecycleState == .active else { return .notRunning }
        // Read silent BEFORE total: both only grow while all-zero, so a racing block can
        // only make silent < total look "hasSignal" if a non-zero block really happened.
        let silent = taper_dsp_silent_frames(dspState)
        let total = taper_dsp_total_frames(dspState)
        if total == 0 { return .warmingUp }
        if silent < total { return .hasSignal }
        return total >= UInt64(sampleRate * 1.5) ? .silentSinceStart : .warmingUp
    }

    public func consumeTelemetry() -> AudioTelemetrySnapshot {
        let raw = taper_dsp_consume_telemetry(dspState)
        let state = lifecycleState
        let silentSuspected = signalStatus() == .silentSinceStart
        return AudioTelemetrySnapshot(
            bundleID: bundleID,
            preGainPeak: raw.preGainPeak,
            postGainPeak: raw.postGainPeak,
            preGainRMS: raw.preGainRMS,
            postGainRMS: raw.postGainRMS,
            effectiveGain: raw.effectiveGain,
            softLimitClipCount: raw.softLimitClipCount,
            exactZeroFrames: raw.silentFrameCount,
            totalFrames: raw.totalFrameCount,
            silentTapSuspected: silentSuspected,
            tapLifecycleState: silentSuspected ? .silentTapSuspected : state,
            isBypassed: state == .bypassed
        )
    }

    public func apply(_ spec: TapUpdateSpec) {
        controlQueue.async { [weak self] in
            guard let self else { return }
            self.lastSpec = spec

            taper_dsp_set_target_gain(self.dspState, spec.linearGain)
            taper_dsp_set_muted(self.dspState, spec.effectiveMuted)
            taper_dsp_set_duck_multiplier(self.dspState, spec.duckMultiplier)
            taper_dsp_set_soft_limit(self.dspState, spec.softLimitAboveUnity)

            let shouldBypass = UnityBypassPolicy.shouldBypass(
                bypassEnabled: spec.bypassAtUnity,
                volume: spec.linearGain,
                effectiveMuted: spec.effectiveMuted,
                duckMultiplier: spec.duckMultiplier,
                effectiveDeviceUID: spec.deviceUID
            )

            if spec.processObjectIDs.isEmpty {
                self.teardownLocked(nextState: .idle)
                return
            }

            if shouldBypass {
                self.teardownLocked(nextState: .bypassed)
                return
            }

            let resolvedUID = self.resolveOutputDeviceUID(spec.deviceUID)
            let sameProcesses = self.activeProcessObjects.sorted() == spec.processObjectIDs.sorted()

            // Helper processes come and go (Chrome tabs, Electron renderers): retarget the
            // live tap instead of tearing it down, which would let the app play at native
            // volume until the new tap starts.
            if self.tapID != kAudioObjectUnknown, self.activeDeviceUID == resolvedUID, !sameProcesses,
               self.retargetTapLocked(processObjectIDs: spec.processObjectIDs) {
                return
            }

            let needsRebuild = self.tapID == kAudioObjectUnknown
                || !sameProcesses
                || self.activeDeviceUID != resolvedUID

            if needsRebuild {
                self.teardownLocked(nextState: .idle)
                do {
                    try self.startLocked(spec: spec, outputDeviceUID: resolvedUID)
                    self.setLifecycle(.active)
                } catch {
                    self.teardownLocked(nextState: .failed)
                    fputs("[TaperHAL] Failed to start tap for \(self.bundleID): \(error.localizedDescription)\n", stderr)
                }
            }
        }
    }

    public func rebuild(processObjectIDs: [UInt32]) {
        controlQueue.async { [weak self] in
            guard let self, let prev = self.lastSpec else { return }
            let wasActive = self.tapID != kAudioObjectUnknown
            self.teardownLocked(nextState: wasActive ? .idle : self.lifecycleState)
            guard wasActive, !processObjectIDs.isEmpty else { return }

            let updated = TapUpdateSpec(
                bundleID: prev.bundleID,
                processObjectIDs: processObjectIDs,
                linearGain: prev.linearGain,
                effectiveMuted: prev.effectiveMuted,
                duckMultiplier: prev.duckMultiplier,
                deviceUID: prev.deviceUID,
                bypassAtUnity: prev.bypassAtUnity,
                softLimitAboveUnity: prev.softLimitAboveUnity,
                duckAttackMs: prev.duckAttackMs,
                duckReleaseMs: prev.duckReleaseMs
            )
            let resolvedUID = self.resolveOutputDeviceUID(updated.deviceUID)
            do {
                try self.startLocked(spec: updated, outputDeviceUID: resolvedUID)
                self.setLifecycle(.active)
            } catch {
                self.teardownLocked(nextState: .failed)
            }
        }
    }

    public func stopSync() {
        controlQueue.sync {
            teardownLocked(nextState: .idle)
        }
    }

    // MARK: - Private HAL Lifecycle (controlQueue only)

    private func resolveOutputDeviceUID(_ requested: String) -> String {
        if requested != "default", !requested.isEmpty {
            return requested
        }
        if let defID = try? CoreAudioQuery.defaultOutputDeviceID(),
           let uid = CoreAudioQuery.deviceUID(for: defID) {
            return uid
        }
        return ""
    }

    private func startLocked(spec: TapUpdateSpec, outputDeviceUID: String) throws {
        guard !outputDeviceUID.isEmpty else {
            throw TaperAudioError.deviceNotFound("default")
        }

        let tapDesc = CATapDescription(stereoMixdownOfProcesses: spec.processObjectIDs)
        tapDesc.uuid = UUID()
        tapDesc.name = "Taper Tap (\(bundleID))"
        tapDesc.isPrivate = true
        tapDesc.muteBehavior = .mutedWhenTapped
        self.tapDescription = tapDesc

        var newTapID: AudioObjectID = kAudioObjectUnknown
        let tapStatus = AudioHardwareCreateProcessTap(tapDesc, &newTapID)
        guard tapStatus == noErr, newTapID != kAudioObjectUnknown else {
            throw TaperAudioError.osStatus(tapStatus, context: "AudioHardwareCreateProcessTap")
        }
        self.tapID = newTapID

        let aggUID = "io.taper.aggregate.\(UUID().uuidString)"
        let aggDesc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Taper Mix (\(bundleID))",
            kAudioAggregateDeviceUIDKey: aggUID,
            kAudioAggregateDeviceMainSubDeviceKey: outputDeviceUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: outputDeviceUID]
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapDesc.uuid.uuidString,
                    kAudioSubTapDriftCompensationKey: true
                ]
            ]
        ]

        var newAggID: AudioObjectID = kAudioObjectUnknown
        let aggStatus = AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &newAggID)
        guard aggStatus == noErr, newAggID != kAudioObjectUnknown else {
            throw TaperAudioError.osStatus(aggStatus, context: "AudioHardwareCreateAggregateDevice")
        }
        self.aggregateDeviceID = newAggID

        let sr = CoreAudioQuery.nominalSampleRate(for: newAggID)
        stateLock.withLock { _sampleRate = sr }
        taper_dsp_init(dspState, sr, Double(spec.duckAttackMs), Double(spec.duckReleaseMs))
        taper_dsp_set_target_gain(dspState, spec.linearGain)
        taper_dsp_set_muted(dspState, spec.effectiveMuted)
        taper_dsp_set_duck_multiplier(dspState, spec.duckMultiplier)
        taper_dsp_set_soft_limit(dspState, spec.softLimitAboveUnity)
        taper_dsp_snap_to_targets(dspState) // start AT the user's level, no ramp from unity

        var newIOProcID: AudioDeviceIOProcID?
        let procStatus = AudioDeviceCreateIOProcID(newAggID, taper_dsp_io_proc_ptr, dspState, &newIOProcID)
        guard procStatus == noErr, let procID = newIOProcID else {
            throw TaperAudioError.osStatus(procStatus, context: "AudioDeviceCreateIOProcID")
        }
        self.ioProcID = procID

        let startStatus = AudioDeviceStart(newAggID, procID)
        guard startStatus == noErr else {
            throw TaperAudioError.osStatus(startStatus, context: "AudioDeviceStart")
        }

        self.activeProcessObjects = spec.processObjectIDs
        self.activeDeviceUID = outputDeviceUID
    }

    private func teardownLocked(nextState: TapLifecycleState) {
        if let procID = ioProcID, aggregateDeviceID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateDeviceID, procID)
            AudioDeviceDestroyIOProcID(aggregateDeviceID, procID)
            ioProcID = nil
        }
        if aggregateDeviceID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            aggregateDeviceID = kAudioObjectUnknown
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = kAudioObjectUnknown
        }
        activeProcessObjects = []
        activeDeviceUID = nil
        tapDescription = nil
        setLifecycle(nextState)
    }

    /// Updates the running tap's process list via `kAudioTapPropertyDescription`
    /// (settable per AudioHardware.h). Returns false so the caller falls back to a rebuild.
    private func retargetTapLocked(processObjectIDs: [UInt32]) -> Bool {
        guard let desc = tapDescription else { return false }
        let previous = desc.processes
        desc.processes = processObjectIDs.map { AudioObjectID($0) }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyDescription,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var ref: CATapDescription = desc
        let status = withUnsafeMutablePointer(to: &ref) { ptr in
            AudioObjectSetPropertyData(tapID, &address, 0, nil, UInt32(MemoryLayout<CATapDescription>.size), ptr)
        }
        guard status == noErr else {
            desc.processes = previous
            fputs("[TaperHAL] In-place tap retarget failed (\(status)) for \(bundleID); rebuilding.\n", stderr)
            return false
        }
        activeProcessObjects = processObjectIDs
        return true
    }
}
