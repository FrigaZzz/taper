import Testing
import Foundation
import CTaperDSP
import CoreAudio

/// Runs one IOProc block on interleaved buffers and returns the output samples.
@discardableResult
private func process(_ state: inout TaperDSPState, input: [Float], inCh: UInt32 = 2,
                     outCh: UInt32 = 2, outFrames: Int? = nil, outFill: Float = 0) -> [Float] {
    var inSamples = input
    let frames = outFrames ?? input.count / Int(inCh)
    var out = [Float](repeating: outFill, count: frames * Int(outCh))
    inSamples.withUnsafeMutableBytes { inPtr in
        out.withUnsafeMutableBytes { outPtr in
            var inList = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: inCh, mDataByteSize: UInt32(inPtr.count), mData: inPtr.baseAddress))
            var outList = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: outCh, mDataByteSize: UInt32(outPtr.count), mData: outPtr.baseAddress))
            _ = taper_dsp_io_proc(0, nil, &inList, nil, &outList, nil, &state)
        }
    }
    return out
}

private func sine(frames: Int, amp: Float = 0.5, ch: Int = 2) -> [Float] {
    var s = [Float](repeating: 0, count: frames * ch)
    for f in 0..<frames {
        let v = amp * sin(2 * Float.pi * 440 * Float(f) / 48_000)
        for c in 0..<ch { s[f * ch + c] = v }
    }
    return s
}

private func freshState() -> TaperDSPState {
    var s = TaperDSPState()
    taper_dsp_init(&s, 48_000, 150, 600)
    return s
}

@Suite struct CTaperDSPTests {
    @Test func softLimiterTransparentBelowKneeAndBoundedAbove() {
        var clipped = false
        #expect(abs(taper_dsp_soft_limit(0.5, &clipped) - 0.5) < 1e-4)
        #expect(!clipped)
        let boosted = taper_dsp_soft_limit(2.0, &clipped)
        #expect(clipped)
        #expect(boosted > 0.85 && boosted <= 1.0)
        #expect(taper_dsp_soft_limit(-50, nil) >= -1.0)
    }

    @Test func unityIsBitExactPassThrough() {
        var st = freshState()
        let input = sine(frames: 512)
        #expect(process(&st, input: input) == input)
    }

    @Test func halfGainMeasures6dBAttenuation() {
        var st = freshState()
        taper_dsp_set_target_gain(&st, 0.5)
        let input = sine(frames: 2400)
        process(&st, input: input) // settle 15 ms ramp
        _ = taper_dsp_consume_telemetry(&st)
        process(&st, input: input)
        let t = taper_dsp_consume_telemetry(&st)
        let db = 20 * log10(Double(t.postGainRMS / t.preGainRMS))
        #expect(abs(db - (-6.02)) < 0.2, "measured \(db) dB")
        #expect(t.silentFrameCount == 0)
    }

    @Test func muteRampsDownWithoutClickAndReachesSilence() {
        var st = freshState()
        taper_dsp_set_muted(&st, true)
        let dc = [Float](repeating: 0.8, count: 4800 * 2) // 100 ms of DC makes the ramp visible
        let out = process(&st, input: dc)
        #expect(out[0] > 0.7, "first sample must not jump to 0 (click)")
        for f in 1..<4800 { #expect(out[f * 2] <= out[(f - 1) * 2]) } // monotonic fade
        #expect(abs(out[out.count - 1]) < 1e-4)
        #expect(process(&st, input: dc).allSatisfy { abs($0) < 1e-4 })
    }

    @Test func boost150StaysBelowFullScaleAndCountsClips() {
        var st = freshState()
        taper_dsp_set_target_gain(&st, 1.5)
        let input = sine(frames: 4800, amp: 0.9)
        process(&st, input: input)
        let out = process(&st, input: input)
        let t = taper_dsp_consume_telemetry(&st)
        #expect(out.allSatisfy { abs($0) < 1.0 })
        #expect(t.softLimitClipCount > 0)

        taper_dsp_set_soft_limit(&st, false)
        let hard = process(&st, input: input)
        #expect(hard.contains { abs($0) > 1.0 }, "limiter off: boost passes through unbounded")
    }

    @Test func duckAttackIsFasterThanRelease() {
        var st = freshState()
        let dc = [Float](repeating: 1.0, count: 7200 * 2) // 150 ms
        taper_dsp_set_duck_multiplier(&st, 0.25)
        let afterAttack = process(&st, input: dc).last!
        #expect(afterAttack < 0.30, "~95% of the way down within 150 ms, got \(afterAttack)")
        taper_dsp_set_duck_multiplier(&st, 1.0)
        let after150Release = process(&st, input: dc).last!
        #expect(after150Release < 0.85, "600 ms release must not be done after 150 ms, got \(after150Release)")
    }

    @Test func silentFramesCountAndResetOnSignal() {
        var st = freshState()
        process(&st, input: [Float](repeating: 0, count: 2400 * 2))
        process(&st, input: [Float](repeating: 0, count: 2400 * 2))
        #expect(taper_dsp_silent_frames(&st) == 4800)
        process(&st, input: sine(frames: 64))
        #expect(taper_dsp_silent_frames(&st) == 0)
    }

    @Test func stereoTapToMultichannelOutputMapsChannelsAndSilencesExtras() {
        var st = freshState()
        var input = [Float](repeating: 0, count: 256 * 2)
        for f in 0..<256 { input[f * 2] = 0.25; input[f * 2 + 1] = -0.5 }
        let out = process(&st, input: input, outCh: 4, outFill: 9) // 9 = stale garbage
        for f in 0..<256 {
            #expect(out[f * 4] == 0.25 && out[f * 4 + 1] == -0.5)
            #expect(out[f * 4 + 2] == 0 && out[f * 4 + 3] == 0)
        }
    }

    @Test func outputLargerThanInputIsZeroFilled() {
        var st = freshState()
        let out = process(&st, input: sine(frames: 128), outFrames: 512, outFill: 9)
        #expect(out[(128 * 2)...].allSatisfy { $0 == 0 }, "no stale HAL memory may reach the speakers")
    }

    @Test func missingInputOrStateYieldsSilence() {
        var out = [Float](repeating: 9, count: 64)
        out.withUnsafeMutableBytes { p in
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: 2, mDataByteSize: UInt32(p.count), mData: p.baseAddress))
            var st = freshState()
            _ = taper_dsp_io_proc(0, nil, nil, nil, &list, nil, &st)
        }
        #expect(out.allSatisfy { $0 == 0 })
        out = [Float](repeating: 9, count: 64)
        out.withUnsafeMutableBytes { p in
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: 2, mDataByteSize: UInt32(p.count), mData: p.baseAddress))
            _ = taper_dsp_io_proc(0, nil, nil, nil, &list, nil, nil)
        }
        #expect(out.allSatisfy { $0 == 0 })
    }

    @Test func nanGainIsRejected() {
        var st = freshState()
        taper_dsp_set_target_gain(&st, .nan)
        taper_dsp_set_duck_multiplier(&st, .nan)
        let out = process(&st, input: [Float](repeating: 0.5, count: 9600))
        #expect(out.allSatisfy { $0.isFinite })
    }
}

@Suite struct CTaperDSPRebuildTests {
    @Test func snapToTargetsStartsAtUserLevelWithoutUnityBurst() {
        var st = TaperDSPState()
        taper_dsp_init(&st, 48_000, 150, 600) // a (re)built tap: currentGain resets to 1.0
        taper_dsp_set_target_gain(&st, 0.3)
        taper_dsp_snap_to_targets(&st)
        let out = process(&st, input: [Float](repeating: 1.0, count: 64))
        #expect(out.allSatisfy { abs($0 - 0.3) < 1e-6 }, "first sample already at 0.3, got \(out[0])")
    }

    @Test func snapRespectsMute() {
        var st = TaperDSPState()
        taper_dsp_init(&st, 48_000, 150, 600)
        taper_dsp_set_muted(&st, true)
        taper_dsp_snap_to_targets(&st)
        #expect(process(&st, input: [Float](repeating: 1.0, count: 64)).allSatisfy { $0 == 0 })
    }

    @Test func totalVersusSilentFramesDistinguishNeverHeardFromPaused() {
        var st = TaperDSPState()
        taper_dsp_init(&st, 48_000, 150, 600)
        process(&st, input: [Float](repeating: 0, count: 960))
        #expect(taper_dsp_silent_frames(&st) == taper_dsp_total_frames(&st)) // never any signal
        process(&st, input: [Float](repeating: 0.1, count: 64))
        process(&st, input: [Float](repeating: 0, count: 960))
        #expect(taper_dsp_silent_frames(&st) < taper_dsp_total_frames(&st)) // paused after playing
    }
}
