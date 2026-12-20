import Testing
import Foundation
@testable import TaperDomain
@testable import TaperLab

@Suite struct TaperDevMCPTests {
    @Test func slapImpulseFilterRespectsThresholdAndCooldown() {
        let filter = SlapImpulseFilter()
        #expect(!filter.evaluate(gMagnitude: 1.02, sensitivityG: 1.8, cooldownMs: 1200, now: 10.0)) // resting gravity
        #expect(filter.evaluate(gMagnitude: 3.1, sensitivityG: 1.8, cooldownMs: 1200, now: 10.5))   // slap
        #expect(!filter.evaluate(gMagnitude: 3.2, sensitivityG: 1.8, cooldownMs: 1200, now: 11.0))  // rebound in cooldown
        #expect(filter.evaluate(gMagnitude: 3.1, sensitivityG: 1.8, cooldownMs: 1200, now: 12.2))   // after cooldown
    }

    @Test func labSensorDisabledByDefault() {
        let cfg = TaperConfig()
        #expect(!cfg.lab.enabled)
        #expect(!cfg.lab.slapToShushEnabled)
        #expect(!cfg.lab.hingeToWhisperEnabled)
        let adapter = MacHardwareSensorAdapter()
        #expect(adapter.translateToDomainAction(event: .slapImpulse(gForce: 2.5), config: cfg.lab) == nil)
    }

    /// 800 Hz gyro traces: a palm slap crosses 3 deg/s right after impact; typing never does.
    @Test func gyroGateRejectsTyping() {
        func trace(_ ys: [Double], x: Double) -> [SlapGyroGate.Sample] {
            ys.enumerated().map { .init(t: 10 + Double($0.offset) * 0.00125, x: x, y: $0.element) }
        }
        #expect(SlapGyroGate.isSlap(gyro: trace([0, 0, -3, -9, -8, -4, 0], x: 6), impactTime: 10.005))
        #expect(!SlapGyroGate.isSlap(gyro: trace(Array(repeating: 0.3, count: 20), x: 0.2), impactTime: 10.005))
    }
}
