import Foundation
import CoreAudio
import AppKit
import Darwin
import TaperDomain

/// Discovers active macOS audio-producing processes via Core Audio Process Objects
/// and resolves nested Chromium/Electron helpers back to their parent `.app` bundle.
public final class CoreAudioProcessDiscovery: ProcessDiscoveryPort, Sendable {
    private let selfPID: pid_t

    public init(selfPID: pid_t = ProcessInfo.processInfo.processIdentifier) {
        self.selfPID = selfPID
    }

    public func snapshotActiveApps(includeIdle: Bool = false) -> [AudioAppProcessGroup] {
        guard let processObjects: [AudioObjectID] = try? CoreAudioQuery.getPropertyArray(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            selector: kAudioHardwarePropertyProcessObjectList
        ) else {
            return []
        }

        struct Bucket {
            var displayName: String
            var objectIDs: [UInt32] = []
            var pids: [Int32] = []
            var isOutput: Bool = false
            var isInput: Bool = false
        }

        var grouped: [String: Bucket] = [:]

        for objID in processObjects {
            let pid: pid_t = (try? CoreAudioQuery.getPropertyData(objectID: objID, selector: kAudioProcessPropertyPID)) ?? -1
            // Invariant: Never tap Taper's own PID
            if pid == selfPID || pid <= 0 { continue }

            let runningOut: UInt32 = (try? CoreAudioQuery.getPropertyData(
                objectID: objID,
                selector: kAudioProcessPropertyIsRunningOutput
            )) ?? 0
            let runningIn: UInt32 = (try? CoreAudioQuery.getPropertyData(
                objectID: objID,
                selector: kAudioProcessPropertyIsRunningInput
            )) ?? 0

            let isOut = runningOut != 0
            let isIn = runningIn != 0
            if !includeIdle && !isOut && !isIn { continue }

            let rawBundle = CoreAudioQuery.getStringProperty(objectID: objID, selector: kAudioProcessPropertyBundleID)
            let (bundleKey, name) = resolveParentApp(pid: pid, rawBundleID: rawBundle)

            var bucket = grouped[bundleKey] ?? Bucket(displayName: name)
            bucket.objectIDs.append(objID)
            if !bucket.pids.contains(pid) {
                bucket.pids.append(pid)
            }
            bucket.isOutput = bucket.isOutput || isOut
            bucket.isInput = bucket.isInput || isIn
            grouped[bundleKey] = bucket
        }

        return grouped.map { key, b in
            AudioAppProcessGroup(
                id: key,
                displayName: b.displayName,
                processObjectIDs: b.objectIDs,
                pids: b.pids,
                isRunningOutput: b.isOutput,
                isRunningInput: b.isInput,
                isUserFacingApp: !key.hasPrefix("pid.")
                    && NSRunningApplication.runningApplications(withBundleIdentifier: key)
                        .contains { $0.activationPolicy == .regular }
            )
        }
        .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    private func resolveParentApp(pid: pid_t, rawBundleID: String?) -> (String, String) {
        // 1. Direct NSRunningApplication lookup
        if let app = NSRunningApplication(processIdentifier: pid), let bid = app.bundleIdentifier {
            let normalized = HelperBundleNormalizer.normalize(bid)
            if normalized != bid,
               let parent = NSRunningApplication.runningApplications(withBundleIdentifier: normalized).first {
                return (normalized, parent.localizedName ?? normalized)
            }
            return (normalized, app.localizedName ?? normalized)
        }

        // 2. Inspect executable path via proc_pidpath to unwrap nested `.app/Contents/Frameworks/... Helper.app`
        if let path = executablePath(for: pid), let outerAppURL = enclosingTopLevelAppURL(from: path) {
            if let bundle = Bundle(url: outerAppURL), let bid = bundle.bundleIdentifier {
                let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? outerAppURL.deletingPathExtension().lastPathComponent
                return (HelperBundleNormalizer.normalize(bid), name)
            }
        }

        // 3. Raw Core Audio bundle ID fallback
        if let raw = rawBundleID, !raw.isEmpty {
            let normalized = HelperBundleNormalizer.normalize(raw)
            if let parent = NSRunningApplication.runningApplications(withBundleIdentifier: normalized).first {
                return (normalized, parent.localizedName ?? normalized)
            }
            let fallbackName = normalized.split(separator: ".").last.map(String.init) ?? normalized
            return (normalized, fallbackName)
        }

        // 4. Standalone CLI process (e.g. taper-tone-gen)
        if let path = executablePath(for: pid) {
            let exeName = URL(fileURLWithPath: path).lastPathComponent
            return ("pid.\(pid)", "\(exeName) (PID \(pid))")
        }

        return ("pid.\(pid)", "Process \(pid)")
    }

    private func executablePath(for pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let ret = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard ret > 0 else { return nil }
        return String(cString: buffer)
    }

    /// Finds the outermost `.app` bundle along an executable path (e.g. Chrome Helper inside Chrome.app).
    private func enclosingTopLevelAppURL(from executablePath: String) -> URL? {
        let components = URL(fileURLWithPath: executablePath).pathComponents
        var prefix: [String] = []
        for comp in components {
            prefix.append(comp)
            if comp.hasSuffix(".app") {
                return NSURL.fileURL(withPathComponents: prefix)
            }
        }
        return nil
    }
}
