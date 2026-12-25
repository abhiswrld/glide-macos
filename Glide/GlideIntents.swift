import AppIntents
import Foundation
import GlideCore

private enum GlideIntentXPC {
    static func withDaemon(_ action: @escaping @Sendable (GlideDaemonProtocol, @escaping @Sendable () -> Void) -> Void) async -> Bool {
        await withCheckedContinuation { continuation in
            let conn = NSXPCConnection(machServiceName: GlideXPC.serviceName, options: .privileged)
            conn.remoteObjectInterface = NSXPCInterface(with: GlideDaemonProtocol.self)
            conn.resume()

            final class Once: @unchecked Sendable {
                private let lock = NSLock()
                private var done = false
                func run(_ block: () -> Void) {
                    lock.lock()
                    defer { lock.unlock() }
                    guard !done else { return }
                    done = true
                    block()
                }
            }

            let once = Once()
            let finish: @Sendable (Bool) -> Void = { ok in
                once.run {
                    conn.invalidate()
                    continuation.resume(returning: ok)
                }
            }

            guard let proxy = conn.remoteObjectProxyWithErrorHandler({ _ in
                finish(false)
            }) as? GlideDaemonProtocol else {
                finish(false)
                return
            }

            action(proxy) {
                finish(true)
            }
        }
    }
}

struct SetChargeLimitIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Charge Limit"
    static let description = IntentDescription("Sets Glide’s battery charge limit between 60% and 100%.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Limit (%)", default: 80, inclusiveRange: (60, 100))
    var limit: Int

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let clamped = max(60, min(100, Int((Double(limit) / 5.0).rounded()) * 5))
        UserDefaults.standard.set(clamped, forKey: "primaryChargeLimit")
        UserDefaults.standard.set(false, forKey: "isTopUpActive")
        let ok = await GlideIntentXPC.withDaemon { proxy, done in
            proxy.setLimit(clamped) { _ in done() }
        }
        return .result(dialog: ok ? "Glide charge limit set to \(clamped)%." : "Could not reach Glide helper daemon.")
    }
}

struct TopUpOnceIntent: AppIntent {
    static let title: LocalizedStringResource = "Top Up Battery to 100%"
    static let description = IntentDescription("Temporarily charges to 100% and restores your limit the next time you unplug.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        UserDefaults.standard.set(true, forKey: "isTopUpActive")
        let ok = await GlideIntentXPC.withDaemon { proxy, done in
            proxy.setLimit(100) { _ in done() }
        }
        return .result(dialog: ok ? "Top-Up enabled — charging to 100% once." : "Could not reach Glide helper daemon.")
    }
}

struct CancelTopUpIntent: AppIntent {
    static let title: LocalizedStringResource = "Cancel Top-Up"
    static let description = IntentDescription("Stops a one-time 100% charge and restores your saved limit.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let raw = UserDefaults.standard.integer(forKey: "primaryChargeLimit")
        let saved = raw == 0 ? 80 : raw
        UserDefaults.standard.set(false, forKey: "isTopUpActive")
        let ok = await GlideIntentXPC.withDaemon { proxy, done in
            proxy.setLimit(saved) { _ in done() }
        }
        return .result(dialog: ok ? "Top-Up canceled — restored limit to \(saved)%." : "Could not reach Glide helper daemon.")
    }
}

struct SetForceDischargeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Force Discharge"
    static let description = IntentDescription("Forces your Mac to run on battery while plugged in.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Enabled", default: true)
    var enabled: Bool

    func perform() async throws -> some IntentResult & ProvidesDialog {
        UserDefaults.standard.set(enabled, forKey: "forceDischargeEnabled")
        UserDefaults.standard.set(enabled, forKey: "isForceDischarging")
        let ok = await GlideIntentXPC.withDaemon { proxy, done in
            proxy.setForceDischarge(enabled) { _ in done() }
        }
        return .result(dialog: ok ? "Force Discharge \(enabled ? "enabled" : "disabled")." : "Could not reach Glide helper daemon.")
    }
}

struct GetBatteryStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Battery Status"
    static let description = IntentDescription("Returns your current battery level, charge limit, health, and temperature.")
    static let openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let s = BatteryReader.read()
        let rawLimit = UserDefaults.standard.integer(forKey: "primaryChargeLimit")
        let limit = UserDefaults.standard.bool(forKey: "isTopUpActive") ? 100 : (rawLimit == 0 ? 80 : rawLimit)
        let state = s.isCharging ? "Charging" : (s.isPluggedIn ? (s.percent >= limit ? "Holding" : "Plugged in") : "On battery")
        let healthStr = s.healthPercent.map { "\($0)%" } ?? "—"
        let tempStr = s.temperatureC.map { String(format: "%.1f°C", $0) } ?? "—"
        let summary = "\(s.percent)% (\(state)) · Limit \(limit)% · Health \(healthStr) · \(tempStr)"
        return .result(value: summary, dialog: "\(summary)")
    }
}

struct GlideShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SetChargeLimitIntent(),
            phrases: [
                "Set charge limit in \(.applicationName)",
                "Limit battery charging with \(.applicationName)",
            ],
            shortTitle: "Set Charge Limit",
            systemImageName: "battery.100.bolt"
        )
        AppShortcut(
            intent: TopUpOnceIntent(),
            phrases: [
                "Top up battery with \(.applicationName)",
                "Charge to 100 percent once with \(.applicationName)",
            ],
            shortTitle: "Top Up to 100%",
            systemImageName: "arrow.up.circle.fill"
        )
        AppShortcut(
            intent: GetBatteryStatusIntent(),
            phrases: [
                "Check battery status in \(.applicationName)",
            ],
            shortTitle: "Battery Status",
            systemImageName: "bolt.batteryblock"
        )
    }
}
