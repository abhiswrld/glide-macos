//
//  ChargeLimiter.swift
//  GlideCore
//
//  Created by Abhinav on 9/15/26.
//

import Foundation

/// Cross-OS charge-limit controller:
/// - macOS 27+: native PowerUIAgent lever (`mclLimitValue` in `com.apple.smartcharging.topoffprotection`)
///   plus Darwin notifyd doorbells so the OS battery meter enforces and displays the limit.
/// - macOS 15 Sequoia / macOS 26 Tahoe (and downgraded macOS 27-era SMC firmware):
///   1. Firmware charge limit (`bfF0`, `bfD0`, `bfE0`) when exposed and writable
///   2. Legacy Apple Silicon charging gate (`CHTE`, or `CH0B` + `CH0C`) with hysteresis loop
///   3. Intel hardware limit (`BCLM`)
///   4. Adapter control fallback (`CHIE`, `CH0J`, `CH0I`) with hysteresis loop
public enum ChargeLimiter {

    public enum Backend: String, Sendable {
        case nativePowerUI
        case smcFirmware
        case smcLegacyCHTE
        case smcLegacyCH0B
        case smcLegacyBCLM
        case smcAdapter
        case unsupported
    }

    public enum LimitError: Error, CustomStringConvertible {
        case notRoot
        case invalidValue(Int)
        case writeFailed
        case smcUnavailable
        case smcWriteFailed(String)

        public var description: String {
            switch self {
            case .notRoot: return "must run as root"
            case .invalidValue(let v): return "\(v) rejected — 60 to 100, steps of 5"
            case .writeFailed: return "cfprefsd rejected the write"
            case .smcUnavailable: return "no supported SMC charge-control keys found"
            case .smcWriteFailed(let msg): return "SMC write failed: \(msg)"
            }
        }
    }

    public static let domain = "com.apple.smartcharging.topoffprotection"
    public static let key = "mclLimitValue"
    public static let doorbell = "com.apple.smartcharging.defaultschanged"
    public static let doorbell2 = "com.apple.powerui.smartcharge"

    public static let daemonPrefsDomain = "com.abhinav.glide-daemon"
    public static let daemonTargetKey = "chargeLimitTarget"

    /// apple only honors detents on native macOS 27; SMC backends accept 20...100
    public static let allowedValues = Array(stride(from: 60, through: 100, by: 5))

    private static let engine = ChargeLimiterEngine()

    public static var currentBackend: Backend {
        engine.detectBackend()
    }

    public static var needsActivePolling: Bool {
        currentBackend != .nativePowerUI && currentBackend != .unsupported
    }

    public static func setLimit(_ limit: Int) throws {
        try engine.setLimit(limit)
    }

    /// only meaningful when running as root for preference-backed limits
    public static func readLimit() -> Int? {
        engine.readLimit()
    }

    public static func reconcile(forceDischargeActive: Bool = false) {
        engine.reconcile(forceDischargeActive: forceDischargeActive)
    }

    public static func prepareForSleep() {
        engine.prepareForSleep()
    }

    public static func statusSummary() -> String {
        engine.statusSummary()
    }
}

public protocol ChargeLimitPreferenceStore: Sendable {
    func readInt(domain: String, key: String) -> Int?
    func writeInt(_ value: Int, domain: String, key: String) -> Bool
    func postNotification(_ name: String)
}

public struct SystemChargeLimitPreferenceStore: ChargeLimitPreferenceStore {
    public init() {}

    public func readInt(domain: String, key: String) -> Int? {
        let value = CFPreferencesCopyValue(
            key as CFString,
            domain as CFString,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        ) as? NSNumber
        return value?.intValue
    }

    public func writeInt(_ value: Int, domain: String, key: String) -> Bool {
        CFPreferencesSetValue(
            key as CFString,
            NSNumber(value: value),
            domain as CFString,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        return CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    }

    public func postNotification(_ name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, CFNotificationName(name as CFString), nil, nil, true)
    }
}

public struct BatteryStatusSample: Sendable {
    public let percent: Int
    public let isPluggedIn: Bool

    public init(percent: Int, isPluggedIn: Bool) {
        self.percent = percent
        self.isPluggedIn = isPluggedIn
    }
}

public final class ChargeLimiterEngine: @unchecked Sendable {

    private struct AdapterKeySpec {
        let key: String
        let enableBytes: [UInt8]
        let disableBytes: [UInt8]
    }

    private static let adapterSpecs: [AdapterKeySpec] = [
        AdapterKeySpec(key: "CHIE", enableBytes: [0x00], disableBytes: [0x08]),
        AdapterKeySpec(key: "CH0J", enableBytes: [0x00], disableBytes: [0x01]),
        AdapterKeySpec(key: "CH0I", enableBytes: [0x00], disableBytes: [0x01]),
    ]

    private let lock = NSLock()
    private let osMajorVersionProvider: @Sendable () -> Int
    private let euidProvider: @Sendable () -> uid_t
    private let smcProvider: @Sendable () -> (any SMCKeyStore)?
    private let batteryProvider: @Sendable () -> BatteryStatusSample
    private let prefs: any ChargeLimitPreferenceStore

    private var cachedTargetLimit: Int?
    private var firmwareWriteBlocked = false
    private var chteWriteBlocked = false
    private var ch0bWriteBlocked = false
    private var bclmWriteBlocked = false

    public init(
        osMajorVersionProvider: @escaping @Sendable () -> Int = { ProcessInfo.processInfo.operatingSystemVersion.majorVersion },
        euidProvider: @escaping @Sendable () -> uid_t = { geteuid() },
        smcProvider: @escaping @Sendable () -> (any SMCKeyStore)? = { SMC.shared },
        batteryProvider: @escaping @Sendable () -> BatteryStatusSample = {
            let snap = BatteryReader.read()
            return BatteryStatusSample(percent: snap.percent, isPluggedIn: snap.isPluggedIn)
        },
        prefs: any ChargeLimitPreferenceStore = SystemChargeLimitPreferenceStore()
    ) {
        self.osMajorVersionProvider = osMajorVersionProvider
        self.euidProvider = euidProvider
        self.smcProvider = smcProvider
        self.batteryProvider = batteryProvider
        self.prefs = prefs
    }

    public func detectBackend() -> ChargeLimiter.Backend {
        lock.lock()
        defer { lock.unlock() }
        return detectBackendLocked()
    }

    private func detectBackendLocked() -> ChargeLimiter.Backend {
        if osMajorVersionProvider() >= 27 {
            return .nativePowerUI
        }
        guard let client = smcProvider() else {
            return .unsupported
        }
        if !firmwareWriteBlocked,
           client.hasReadableKey("bfF0", expectedSize: 1),
           client.hasReadableKey("bfD0", expectedSize: 4),
           client.hasReadableKey("bfE0", expectedSize: 4) {
            return .smcFirmware
        }
        if !chteWriteBlocked, client.hasReadableKey("CHTE", expectedSize: 4) {
            return .smcLegacyCHTE
        }
        if !ch0bWriteBlocked,
           client.hasReadableKey("CH0B", expectedSize: 1),
           client.hasReadableKey("CH0C", expectedSize: 1) {
            return .smcLegacyCH0B
        }
        if !bclmWriteBlocked, client.hasReadableKey("BCLM", expectedSize: 1) {
            return .smcLegacyBCLM
        }
        if adapterSpecLocked(client: client) != nil {
            return .smcAdapter
        }
        return .unsupported
    }

    private func adapterSpecLocked(client: any SMCKeyStore) -> AdapterKeySpec? {
        Self.adapterSpecs.first { client.hasReadableKey($0.key, expectedSize: 1) }
    }

    public func setLimit(_ limit: Int) throws {
        guard euidProvider() == 0 else { throw ChargeLimiter.LimitError.notRoot }

        let backend = detectBackend()
        if backend == .nativePowerUI {
            guard ChargeLimiter.allowedValues.contains(limit) else {
                throw ChargeLimiter.LimitError.invalidValue(limit)
            }
            guard prefs.writeInt(limit, domain: ChargeLimiter.domain, key: ChargeLimiter.key) else {
                throw ChargeLimiter.LimitError.writeFailed
            }
            prefs.postNotification(ChargeLimiter.doorbell)
            prefs.postNotification(ChargeLimiter.doorbell2)
            return
        }

        // SMC backends on macOS 15/26 support 20...100 (e.g. Sailing below 60% or Smart Charging schedules)
        guard (20...100).contains(limit) else {
            throw ChargeLimiter.LimitError.invalidValue(limit)
        }

        lock.lock()
        defer { lock.unlock() }

        guard let client = smcProvider() else {
            throw ChargeLimiter.LimitError.smcUnavailable
        }

        try applyWithFallbackLocked(limit: limit, client: client, forceImmediateEnableBelowLimit: true)
        cachedTargetLimit = limit
        _ = prefs.writeInt(limit, domain: ChargeLimiter.daemonPrefsDomain, key: ChargeLimiter.daemonTargetKey)
    }

    public func readLimit() -> Int? {
        lock.lock()
        defer { lock.unlock() }

        let backend = detectBackendLocked()
        if backend == .nativePowerUI {
            return prefs.readInt(domain: ChargeLimiter.domain, key: ChargeLimiter.key)
        }

        if backend == .smcFirmware, let client = smcProvider() {
            if let active = try? client.readKey("bfF0"), active.bytes.first == 0x02,
               let upper = try? client.readLittleEndianUInt32("bfD0"), (10...100).contains(Int(upper)) {
                return Int(upper)
            }
        }

        if let cachedTargetLimit {
            return cachedTargetLimit
        }
        if let saved = prefs.readInt(domain: ChargeLimiter.daemonPrefsDomain, key: ChargeLimiter.daemonTargetKey) {
            cachedTargetLimit = saved
            return saved
        }
        return nil
    }

    public func reconcile(forceDischargeActive: Bool = false) {
        guard euidProvider() == 0 else { return }

        lock.lock()
        defer { lock.unlock() }

        let backend = detectBackendLocked()
        guard backend != .nativePowerUI, backend != .unsupported else { return }
        guard let client = smcProvider() else { return }

        let target = cachedTargetLimit ?? prefs.readInt(domain: ChargeLimiter.daemonPrefsDomain, key: ChargeLimiter.daemonTargetKey)
        if cachedTargetLimit == nil, let target {
            cachedTargetLimit = target
        }

        if forceDischargeActive && backend == .smcAdapter {
            if let spec = adapterSpecLocked(client: client),
               let cur = try? client.readKey(spec.key), cur.bytes != spec.disableBytes {
                try? client.writeKey(spec.key, bytes: spec.disableBytes)
            }
            return
        }

        guard let target else { return }
        try? applyWithFallbackLocked(limit: target, client: client, forceImmediateEnableBelowLimit: false)
    }

    public func prepareForSleep() {
        guard euidProvider() == 0 else { return }

        lock.lock()
        defer { lock.unlock() }

        let backend = detectBackendLocked()
        guard let client = smcProvider() else { return }
        let target = cachedTargetLimit ?? prefs.readInt(domain: ChargeLimiter.daemonPrefsDomain, key: ChargeLimiter.daemonTargetKey) ?? 100
        guard target < 100 else { return }

        switch backend {
        case .smcLegacyCHTE:
            if let cur = try? client.readKey("CHTE"), cur.bytes == [0x00, 0x00, 0x00, 0x00] {
                try? client.writeKey("CHTE", bytes: [0x01, 0x00, 0x00, 0x00])
            }
        case .smcLegacyCH0B:
            if let cur = try? client.readKey("CH0B"), cur.bytes == [0x00] {
                try? client.writeKey("CH0B", bytes: [0x02])
                try? client.writeKey("CH0C", bytes: [0x02])
            }
        default:
            break
        }
    }

    public func statusSummary() -> String {
        lock.lock()
        defer { lock.unlock() }

        let backend = detectBackendLocked()
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        let target = cachedTargetLimit ?? prefs.readInt(domain: ChargeLimiter.daemonPrefsDomain, key: ChargeLimiter.daemonTargetKey)
        let sample = batteryProvider()
        var parts = [
            "macOS: \(osVer)",
            "backend: \(backend.rawValue)",
            "battery: \(sample.percent)% (pluggedIn=\(sample.isPluggedIn))",
            "savedTarget: \(target.map { "\($0)%" } ?? "none")",
        ]
        if let client = smcProvider() {
            if backend == .smcFirmware,
               let bfF0 = try? client.readKey("bfF0").bytes,
               let bfD0 = try? client.readLittleEndianUInt32("bfD0"),
               let bfE0 = try? client.readLittleEndianUInt32("bfE0") {
                parts.append("bfF0=\(bfF0) upper=\(bfD0)% lower=\(bfE0)%")
            } else if backend == .smcLegacyCHTE, let chte = try? client.readKey("CHTE").bytes {
                parts.append("CHTE=\(chte)")
            } else if backend == .smcLegacyCH0B,
                      let ch0b = try? client.readKey("CH0B").bytes,
                      let ch0c = try? client.readKey("CH0C").bytes {
                parts.append("CH0B=\(ch0b) CH0C=\(ch0c)")
            } else if backend == .smcAdapter, let spec = adapterSpecLocked(client: client),
                      let val = try? client.readKey(spec.key).bytes {
                parts.append("\(spec.key)=\(val)")
            }
        }
        return parts.joined(separator: " | ")
    }

    private func applyWithFallbackLocked(
        limit: Int,
        client: any SMCKeyStore,
        forceImmediateEnableBelowLimit: Bool
    ) throws {
        while true {
            let backend = detectBackendLocked()
            switch backend {
            case .smcFirmware:
                do {
                    try applyFirmwareLimit(limit: limit, client: client)
                    return
                } catch {
                    firmwareWriteBlocked = true
                    if detectBackendLocked() == .unsupported {
                        throw ChargeLimiter.LimitError.smcWriteFailed("\(error)")
                    }
                }
            case .smcLegacyCHTE:
                do {
                    try applyLegacyCHTE(limit: limit, client: client, forceImmediateEnableBelowLimit: forceImmediateEnableBelowLimit)
                    return
                } catch {
                    chteWriteBlocked = true
                    if detectBackendLocked() == .unsupported {
                        throw ChargeLimiter.LimitError.smcWriteFailed("\(error)")
                    }
                }
            case .smcLegacyCH0B:
                do {
                    try applyLegacyCH0B(limit: limit, client: client, forceImmediateEnableBelowLimit: forceImmediateEnableBelowLimit)
                    return
                } catch {
                    ch0bWriteBlocked = true
                    if detectBackendLocked() == .unsupported {
                        throw ChargeLimiter.LimitError.smcWriteFailed("\(error)")
                    }
                }
            case .smcLegacyBCLM:
                do {
                    try applyLegacyBCLM(limit: limit, client: client)
                    return
                } catch {
                    bclmWriteBlocked = true
                    if detectBackendLocked() == .unsupported {
                        throw ChargeLimiter.LimitError.smcWriteFailed("\(error)")
                    }
                }
            case .smcAdapter:
                do {
                    try applyAdapterLimit(limit: limit, client: client, forceImmediateEnableBelowLimit: forceImmediateEnableBelowLimit)
                    return
                } catch {
                    throw ChargeLimiter.LimitError.smcWriteFailed("\(error)")
                }
            case .nativePowerUI, .unsupported:
                throw ChargeLimiter.LimitError.smcUnavailable
            }
        }
    }

    private func applyFirmwareLimit(limit: Int, client: any SMCKeyStore) throws {
        let curActive = (try? client.readKey("bfF0").bytes.first) ?? 0xFF
        if limit >= 100 {
            if curActive != 0x00 {
                try client.writeKey("bfF0", bytes: [0x00])
            }
            return
        }

        let upper = UInt32(limit)
        let lower = UInt32(max(10, limit - 1))
        let curUpper = try? client.readLittleEndianUInt32("bfD0")
        let curLower = try? client.readLittleEndianUInt32("bfE0")

        if curActive == 0x02 && curUpper == upper && curLower == lower {
            return
        }

        // Write order required by macOS 27-era SMC firmware: deactivate -> upper -> lower -> activate.
        try client.writeKey("bfF0", bytes: [0x00])
        try client.writeLittleEndianUInt32("bfD0", value: upper)
        try client.writeLittleEndianUInt32("bfE0", value: lower)
        try client.writeKey("bfF0", bytes: [0x02])
    }

    private func applyLegacyCHTE(limit: Int, client: any SMCKeyStore, forceImmediateEnableBelowLimit: Bool) throws {
        let enableBytes: [UInt8] = [0x00, 0x00, 0x00, 0x00]
        let disableBytes: [UInt8] = [0x01, 0x00, 0x00, 0x00]
        let current = try? client.readKey("CHTE").bytes
        let isEnabled = (current == enableBytes)

        if limit >= 100 {
            if !isEnabled {
                try client.writeKey("CHTE", bytes: enableBytes)
            }
            return
        }

        let percent = batteryProvider().percent
        let lower = max(10, limit - 2)
        if percent >= limit {
            if isEnabled {
                try client.writeKey("CHTE", bytes: disableBytes)
            }
        } else if forceImmediateEnableBelowLimit || percent <= lower {
            if !isEnabled {
                try client.writeKey("CHTE", bytes: enableBytes)
            }
        }
    }

    private func applyLegacyCH0B(limit: Int, client: any SMCKeyStore, forceImmediateEnableBelowLimit: Bool) throws {
        let curB = try? client.readKey("CH0B").bytes.first
        let curC = try? client.readKey("CH0C").bytes.first
        let isEnabled = (curB == 0x00 && curC == 0x00)

        if limit >= 100 {
            if !isEnabled {
                try client.writeKey("CH0B", bytes: [0x00])
                try client.writeKey("CH0C", bytes: [0x00])
            }
            return
        }

        let percent = batteryProvider().percent
        let lower = max(10, limit - 2)
        if percent >= limit {
            if curB != 0x02 || curC != 0x02 {
                try client.writeKey("CH0B", bytes: [0x02])
                try client.writeKey("CH0C", bytes: [0x02])
            }
        } else if forceImmediateEnableBelowLimit || percent <= lower {
            if !isEnabled {
                try client.writeKey("CH0B", bytes: [0x00])
                try client.writeKey("CH0C", bytes: [0x00])
            }
        }
    }

    private func applyLegacyBCLM(limit: Int, client: any SMCKeyStore) throws {
        let targetByte = UInt8(clamping: limit)
        if let cur = try? client.readKey("BCLM").bytes.first, cur == targetByte {
            return
        }
        try client.writeKey("BCLM", bytes: [targetByte])
    }

    private func applyAdapterLimit(limit: Int, client: any SMCKeyStore, forceImmediateEnableBelowLimit: Bool) throws {
        guard let spec = adapterSpecLocked(client: client) else {
            throw ChargeLimiter.LimitError.smcUnavailable
        }
        let current = try? client.readKey(spec.key).bytes
        let isEnabled = (current == spec.enableBytes)

        if limit >= 100 {
            if !isEnabled {
                try client.writeKey(spec.key, bytes: spec.enableBytes)
            }
            return
        }

        let pluggedIn: Bool
        if let acw = try? client.readKey("AC-W").bytes.first {
            pluggedIn = Int8(bitPattern: acw) > 0
        } else {
            pluggedIn = batteryProvider().isPluggedIn
        }
        guard pluggedIn else { return }

        let percent = batteryProvider().percent
        let lower = max(10, limit - 5)
        if percent >= limit {
            if current != spec.disableBytes {
                try client.writeKey(spec.key, bytes: spec.disableBytes)
            }
        } else if forceImmediateEnableBelowLimit || percent <= lower {
            if !isEnabled {
                try client.writeKey(spec.key, bytes: spec.enableBytes)
            }
        }
    }
}
