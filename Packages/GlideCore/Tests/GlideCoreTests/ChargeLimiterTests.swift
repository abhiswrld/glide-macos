import Foundation
import Testing
@testable import GlideCore

final class MockSMC: SMCKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    var values: [String: SMCClient.Value] = [:]
    var blockedWriteKeys: Set<String> = []
    var writeHistory: [(key: String, bytes: [UInt8])] = []

    init(_ initial: [String: (type: String, bytes: [UInt8])] = [:]) {
        for (k, v) in initial {
            values[k] = SMCClient.Value(key: k, type: v.type, bytes: v.bytes)
        }
    }

    func readKey(_ key: String) throws -> SMCClient.Value {
        lock.lock()
        defer { lock.unlock() }
        guard let v = values[key], !v.bytes.isEmpty else {
            throw SMCClient.SMCError.smcStatus(0x84)
        }
        return v
    }

    func writeKey(_ key: String, bytes: [UInt8]) throws {
        lock.lock()
        defer { lock.unlock() }
        if blockedWriteKeys.contains(key) {
            throw SMCClient.SMCError.iokit(-536870207) // kIOReturnNotPrivileged
        }
        let type = values[key]?.type ?? "hex_"
        values[key] = SMCClient.Value(key: key, type: type, bytes: bytes)
        writeHistory.append((key, bytes))
    }
}

final class MockPrefs: ChargeLimitPreferenceStore, @unchecked Sendable {
    private let lock = NSLock()
    var ints: [String: Int] = [:]
    var notifications: [String] = []

    func readInt(domain: String, key: String) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        return ints["\(domain):\(key)"]
    }

    func writeInt(_ value: Int, domain: String, key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        ints["\(domain):\(key)"] = value
        return true
    }

    func postNotification(_ name: String) {
        lock.lock()
        defer { lock.unlock() }
        notifications.append(name)
    }
}

@Suite("ChargeLimiterEngine")
struct ChargeLimiterTests {

    @Test("macOS 27 uses native PowerUI and preserves multiples-of-5 validation")
    func nativeMacOS27() throws {
        let prefs = MockPrefs()
        let engine = ChargeLimiterEngine(
            osMajorVersionProvider: { 27 },
            euidProvider: { 0 },
            smcProvider: { nil },
            prefs: prefs
        )

        #expect(engine.detectBackend() == .nativePowerUI)
        #expect(engine.readLimit() == nil)

        try engine.setLimit(80)
        #expect(engine.readLimit() == 80)
        #expect(prefs.ints["\(ChargeLimiter.domain):\(ChargeLimiter.key)"] == 80)
        #expect(prefs.notifications == [ChargeLimiter.doorbell, ChargeLimiter.doorbell2])

        #expect(throws: ChargeLimiter.LimitError.self) {
            try engine.setLimit(73)
        }
    }

    @Test("Sequoia with macOS 27 firmware uses bfF0/bfD0/bfE0 in exact write order")
    func sequoiaFirmwareLimit() throws {
        let smc = MockSMC([
            "bfF0": ("ui8 ", [0x00]),
            "bfD0": ("ui32", [0x00, 0x00, 0x00, 0x00]),
            "bfE0": ("ui32", [0x00, 0x00, 0x00, 0x00]),
            "CHIE": ("hex_", [0x00]),
        ])
        let prefs = MockPrefs()
        let engine = ChargeLimiterEngine(
            osMajorVersionProvider: { 15 },
            euidProvider: { 0 },
            smcProvider: { smc },
            prefs: prefs
        )

        #expect(engine.detectBackend() == .smcFirmware)
        #expect(engine.readLimit() == nil)

        try engine.setLimit(80)
        #expect(engine.readLimit() == 80)
        #expect(smc.writeHistory.map(\.key) == ["bfF0", "bfD0", "bfE0", "bfF0"])
        #expect(smc.writeHistory[0].bytes == [0x00])
        #expect(smc.writeHistory[1].bytes == [0x50, 0x00, 0x00, 0x00]) // 80 LE
        #expect(smc.writeHistory[2].bytes == [0x4f, 0x00, 0x00, 0x00]) // 79 LE
        #expect(smc.writeHistory[3].bytes == [0x02])

        // Reconcile repairs firmware state if sleep/powerd cleared bfF0
        smc.values["bfF0"] = SMCClient.Value(key: "bfF0", type: "ui8 ", bytes: [0x00])
        engine.reconcile()
        #expect(smc.values["bfF0"]?.bytes == [0x02])
        #expect(smc.values["bfD0"]?.bytes == [0x50, 0x00, 0x00, 0x00])

        // Disabling at 100 writes 0x00 to bfF0
        try engine.setLimit(100)
        #expect(smc.values["bfF0"]?.bytes == [0x00])
        #expect(engine.readLimit() == 100)
    }

    @Test("Sequoia with CHTE toggles charging with hysteresis and pre-sleep protection")
    func sequoiaLegacyCHTE() throws {
        final class Box: @unchecked Sendable { var percent = 70 }
        let box = Box()
        let smc = MockSMC([
            "CHTE": ("ui32", [0x00, 0x00, 0x00, 0x00]),
        ])
        let prefs = MockPrefs()
        let engine = ChargeLimiterEngine(
            osMajorVersionProvider: { 15 },
            euidProvider: { 0 },
            smcProvider: { smc },
            batteryProvider: { BatteryStatusSample(percent: box.percent, isPluggedIn: true) },
            prefs: prefs
        )

        #expect(engine.detectBackend() == .smcLegacyCHTE)
        try engine.setLimit(80)
        #expect(smc.values["CHTE"]?.bytes == [0x00, 0x00, 0x00, 0x00])

        // Hit upper limit -> disable charging
        box.percent = 80
        engine.reconcile()
        #expect(smc.values["CHTE"]?.bytes == [0x01, 0x00, 0x00, 0x00])

        // Hysteresis band (79%) -> stays disabled
        box.percent = 79
        engine.reconcile()
        #expect(smc.values["CHTE"]?.bytes == [0x01, 0x00, 0x00, 0x00])

        // Drops to lower (78%) -> re-enables charging
        box.percent = 78
        engine.reconcile()
        #expect(smc.values["CHTE"]?.bytes == [0x00, 0x00, 0x00, 0x00])

        // Pre-sleep disables charging when limit < 100
        engine.prepareForSleep()
        #expect(smc.values["CHTE"]?.bytes == [0x01, 0x00, 0x00, 0x00])
    }

    @Test("Sequoia with CH0B + CH0C toggles both keys")
    func sequoiaLegacyCH0B() throws {
        let smc = MockSMC([
            "CH0B": ("hex_", [0x00]),
            "CH0C": ("hex_", [0x00]),
        ])
        let prefs = MockPrefs()
        let engine = ChargeLimiterEngine(
            osMajorVersionProvider: { 15 },
            euidProvider: { 0 },
            smcProvider: { smc },
            batteryProvider: { BatteryStatusSample(percent: 85, isPluggedIn: true) },
            prefs: prefs
        )

        #expect(engine.detectBackend() == .smcLegacyCH0B)
        try engine.setLimit(80)
        #expect(smc.values["CH0B"]?.bytes == [0x02])
        #expect(smc.values["CH0C"]?.bytes == [0x02])

        try engine.setLimit(100)
        #expect(smc.values["CH0B"]?.bytes == [0x00])
        #expect(smc.values["CH0C"]?.bytes == [0x00])
    }

    @Test("Blocked bfF0 write automatically falls back to CHIE adapter mode")
    func gatedFirmwareFallsBackToAdapter() throws {
        let smc = MockSMC([
            "bfF0": ("ui8 ", [0x00]),
            "bfD0": ("ui32", [0x00, 0x00, 0x00, 0x00]),
            "bfE0": ("ui32", [0x00, 0x00, 0x00, 0x00]),
            "CHIE": ("hex_", [0x00]),
            "AC-W": ("si8 ", [0x01]),
        ])
        smc.blockedWriteKeys.insert("bfF0")
        let prefs = MockPrefs()
        let engine = ChargeLimiterEngine(
            osMajorVersionProvider: { 15 },
            euidProvider: { 0 },
            smcProvider: { smc },
            batteryProvider: { BatteryStatusSample(percent: 82, isPluggedIn: true) },
            prefs: prefs
        )

        try engine.setLimit(80)
        #expect(engine.detectBackend() == .smcAdapter)
        #expect(smc.values["CHIE"]?.bytes == [0x08])

        // Force discharge takes precedence over adapter restore
        try engine.setLimit(100)
        #expect(smc.values["CHIE"]?.bytes == [0x00])
        engine.reconcile(forceDischargeActive: true)
        #expect(smc.values["CHIE"]?.bytes == [0x08])
    }
}
