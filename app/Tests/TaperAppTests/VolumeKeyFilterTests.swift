import AppKit
import IOKit
import Testing
@testable import TaperApp

@Suite struct VolumeKeyFilterTests {
    @Test func plainVolumePressStaysWithSystemEvenIfControlIsPressedMidHold() throws {
        var filter = VolumeKeyFilter()
        #expect(filter.handle(try key(NX_KEYTYPE_SOUND_UP)) == .passThrough)
        #expect(filter.handle(try key(NX_KEYTYPE_SOUND_UP, flags: .control, isRepeat: true)) == .passThrough)
        #expect(filter.handle(try key(NX_KEYTYPE_SOUND_UP, flags: .control, isDown: false)) == .passThrough)
    }

    @Test func shortcutAdjustsAndNeverLeaksItsHeldPressToSystemVolume() throws {
        var filter = VolumeKeyFilter()
        #expect(filter.handle(try key(NX_KEYTYPE_SOUND_DOWN, flags: .control)) == .adjust(-0.05))
        #expect(filter.handle(try key(NX_KEYTYPE_SOUND_DOWN, flags: .control, isRepeat: true)) == .adjust(-0.05))
        #expect(filter.handle(try key(NX_KEYTYPE_SOUND_DOWN, isRepeat: true)) == .consume)
        #expect(filter.handle(try key(NX_KEYTYPE_SOUND_DOWN, isDown: false)) == .consume)
        #expect(filter.handle(try key(NX_KEYTYPE_SOUND_DOWN)) == .passThrough)
        #expect(filter.handle(try key(NX_KEYTYPE_SOUND_UP, flags: .control)) == .adjust(0.05))
    }

    @Test func nativeVolumeModifiersAndMuteAreNotConsumed() throws {
        var filter = VolumeKeyFilter()
        #expect(filter.handle(try key(NX_KEYTYPE_SOUND_UP, flags: .option)) == .passThrough)
        #expect(filter.handle(try key(NX_KEYTYPE_SOUND_UP, flags: [.option, .shift])) == .passThrough)
        #expect(filter.handle(try key(NX_KEYTYPE_SOUND_UP, flags: [.control, .option])) == .passThrough)
        #expect(VolumeKeyFilter.Key(try event(NX_KEYTYPE_MUTE, flags: .control)) == nil)
    }

    private func key(_ code: Int32, flags: NSEvent.ModifierFlags = [], isDown: Bool = true,
                     isRepeat: Bool = false) throws -> VolumeKeyFilter.Key {
        let input = try event(code, flags: flags, isDown: isDown, isRepeat: isRepeat)
        let cgEvent = try #require(input.cgEvent)
        let observed = try #require(NSEvent(cgEvent: cgEvent))
        return try #require(VolumeKeyFilter.Key(observed))
    }

    private func event(_ code: Int32, flags: NSEvent.ModifierFlags, isDown: Bool = true,
                       isRepeat: Bool = false) throws -> NSEvent {
        let data = Int(code) << 16 | Int(isDown ? NX_KEYDOWN : NX_KEYUP) << 8 | (isRepeat ? 1 : 0)
        return try #require(NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                              timestamp: 0, windowNumber: 0, context: nil,
                                              subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS), data1: data, data2: 0))
    }
}
