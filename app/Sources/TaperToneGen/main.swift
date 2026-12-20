import Foundation
import AVFoundation

/// Standalone separate-PID sine wave generator used by `taper-mcp` to verify
/// live Core Audio Process Taps without requiring a human to open Spotify/Chrome.
/// Usage: taper-tone-gen --freq 440 --amp 0.25 --duration 20 --label test-tone

var freqHz: Double = 440.0
var amplitude: Float = 0.20
var durationSec: Double = 15.0

let args = CommandLine.arguments
var i = 1
while i < args.count {
    switch args[i] {
    case "--freq" where i + 1 < args.count:
        freqHz = Double(args[i + 1]) ?? freqHz; i += 2
    case "--amp" where i + 1 < args.count:
        amplitude = min(max(Float(args[i + 1]) ?? amplitude, 0.01), 0.95); i += 2
    case "--duration" where i + 1 < args.count:
        durationSec = max(0.5, Double(args[i + 1]) ?? durationSec); i += 2
    default:
        i += 1
    }
}

let engine = AVAudioEngine()
let mainMixer = engine.mainMixerNode
let format = mainMixer.outputFormat(forBus: 0)
let sampleRate = format.sampleRate > 0 ? format.sampleRate : 48000.0
let phaseIncrement = (2.0 * Double.pi * freqHz) / sampleRate

final class PhaseBox: @unchecked Sendable {
    var phase: Double = 0.0
}
let box = PhaseBox()

let sourceNode = AVAudioSourceNode { _, _, frameCount, audioBufferList -> OSStatus in
    let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
    for frame in 0..<Int(frameCount) {
        let sample = Float(sin(box.phase)) * amplitude
        box.phase += phaseIncrement
        if box.phase >= 2.0 * Double.pi { box.phase -= 2.0 * Double.pi }
        for buf in abl {
            if let ptr = buf.mData?.assumingMemoryBound(to: Float.self) {
                ptr[frame] = sample
            }
        }
    }
    return noErr
}

engine.attach(sourceNode)
engine.connect(sourceNode, to: mainMixer, format: format)

signal(SIGINT) { _ in exit(0) }
signal(SIGTERM) { _ in exit(0) }

do {
    try engine.start()
    fputs("[taper-tone-gen] PID=\(ProcessInfo.processInfo.processIdentifier) emitting \(freqHz)Hz amp=\(amplitude) for \(durationSec)s\n", stderr)
    Thread.sleep(forTimeInterval: durationSec)
    engine.stop()
} catch {
    fputs("[taper-tone-gen] Failed to start AVAudioEngine: \(error.localizedDescription)\n", stderr)
    exit(1)
}
