import Foundation
import GlideCore
import IOKit.pwr_mgt

// MARK: - History Entry

struct BatteryHistoryEntry: Codable, Identifiable {
    var id: Date { date }
    let date: Date
    let healthPercent: Int
    let cycleCount: Int
    let maxCapacity: Int?
    let designCapacity: Int?
}


// MARK: - Short Term History Entry

struct ShortTermBatteryEntry: Codable, Identifiable {
    var id: Date { date }
    let date: Date
    let percent: Int
}

// MARK: - Charging Session Tracking

struct SessionPoint: Codable, Identifiable, Equatable {
    var id: Date { date }
    let date: Date
    let watts: Double
    let tempC: Double?
    let percent: Int
}

struct ChargingSession: Codable, Identifiable, Equatable {
    let id: UUID
    let startedAt: Date
    var endedAt: Date?
    let startPercent: Int
    var endPercent: Int
    var peakTempC: Double
    var peakWatts: Double
    var points: [SessionPoint]

    var durationMinutes: Int {
        let end = endedAt ?? points.last?.date ?? startedAt
        return max(0, Int((end.timeIntervalSince(startedAt) / 60.0).rounded()))
    }
}

// MARK: - Power Profiles

struct GlideProfileConfig: Codable, Equatable {
    var name: String
    var limit: Int
    var sailing: Bool
    var heatProtection: Bool
    var topUp: Bool

    init(name: String, limit: Int, sailing: Bool, heatProtection: Bool, topUp: Bool) {
        self.name = name
        self.limit = limit
        self.sailing = sailing
        self.heatProtection = heatProtection
        self.topUp = topUp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.limit = try c.decode(Int.self, forKey: .limit)
        self.sailing = try c.decode(Bool.self, forKey: .sailing)
        self.heatProtection = try c.decode(Bool.self, forKey: .heatProtection)
        self.topUp = try c.decode(Bool.self, forKey: .topUp)
    }
}

enum GlideProfile: String, CaseIterable, Identifiable {
    case desk, travel, preserve, custom1, custom2
    var id: String { rawValue }

    var isProOnly: Bool {
        self == .custom1 || self == .custom2
    }

    static var freeCases: [GlideProfile] {
        [.desk, .travel, .preserve]
    }

    var defaultLabel: String {
        switch self {
        case .desk: return "Desk"
        case .travel: return "Travel"
        case .preserve: return "Preserve"
        case .custom1: return "Focus"
        case .custom2: return "Gaming"
        }
    }

    var displayName: String {
        let trimmed = config.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultLabel : trimmed
    }

    var label: String { displayName }

    var icon: String {
        switch self {
        case .desk: return "desktopcomputer"
        case .travel: return "airplane"
        case .preserve: return "leaf.fill"
        case .custom1: return "moon.fill"
        case .custom2: return "flame.fill"
        }
    }

    var defaultConfig: GlideProfileConfig {
        switch self {
        case .desk:
            return GlideProfileConfig(name: "Desk", limit: 80, sailing: true, heatProtection: true, topUp: false)
        case .travel:
            return GlideProfileConfig(name: "Travel", limit: 100, sailing: false, heatProtection: true, topUp: true)
        case .preserve:
            return GlideProfileConfig(name: "Preserve", limit: 60, sailing: false, heatProtection: true, topUp: false)
        case .custom1:
            return GlideProfileConfig(name: "Focus", limit: 70, sailing: false, heatProtection: true, topUp: false)
        case .custom2:
            return GlideProfileConfig(name: "Gaming", limit: 85, sailing: true, heatProtection: true, topUp: false)
        }
    }

    private var storageKey: String { "profileConfig_\(rawValue)" }

    var config: GlideProfileConfig {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(GlideProfileConfig.self, from: data) else {
            return defaultConfig
        }
        return decoded
    }

    func saveConfig(_ cfg: GlideProfileConfig) {
        if let data = try? JSONEncoder().encode(cfg) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    func resetConfig() {
        UserDefaults.standard.removeObject(forKey: storageKey)
    }

    @MainActor
    func apply() {
        let defaults = UserDefaults.standard
        let cfg = config
        defaults.set(false, forKey: "forceDischargeEnabled")
        defaults.set(false, forKey: "isForceDischarging")
        defaults.set(false, forKey: "isSailing")
        DaemonModel.shared?.setForceDischarge(false)

        if cfg.topUp {
            defaults.set(true, forKey: "isTopUpActive")
            defaults.set(false, forKey: "topUpNotified")
            DaemonModel.shared?.setLimit(100, persist: false)
        } else {
            defaults.set(false, forKey: "isTopUpActive")
            defaults.set(false, forKey: "topUpNotified")
            defaults.set(cfg.limit, forKey: "primaryChargeLimit")
            if LicenseManager.shared.isPro {
                defaults.set(cfg.heatProtection, forKey: "heatProtectionEnabled")
                defaults.set(cfg.sailing, forKey: "sailingEnabled")
                if cfg.sailing {
                    let deltaRaw = defaults.integer(forKey: "sailingDelta")
                    let delta = deltaRaw == 0 ? 5 : max(3, min(20, deltaRaw))
                    let lower = max(20, cfg.limit - delta)
                    defaults.set(lower, forKey: "sailingLowerLimit")
                }
            }
            DaemonModel.shared?.setLimit(cfg.limit, persist: true)
        }
        defaults.set(rawValue, forKey: "activeProfile")
    }
}

// MARK: - Battery Model

@MainActor
final class BatteryModel: ObservableObject {

    @Published var snapshot: BatterySnapshot?
    @Published var history: [BatteryHistoryEntry] = []
    @Published var shortTermHistory: [ShortTermBatteryEntry] = []
    @Published var currentSession: ChargingSession?
    @Published var recentSessions: [ChargingSession] = []

    var onUpdate: ((BatterySnapshot) -> Void)?

    private var lastPluggedIn: Bool?
    private var powerChangedAt = Date()
    private var sleepAssertionID: IOPMAssertionID = 0
    private var lastSetLEDColor: Int = -1
    private var lastChargingSampleAt: Date?
    private var lowBatteryAlertSent: Bool = false
    private var thermalAlertSent: Bool = false

    private var isUIVisible: Bool = false
    private var pollingTask: Task<Void, Never>?

    /// nil until the power state has been stable long enough for a real estimate
    var timeRemaining: String? {
        guard let s = snapshot,
              !s.isPluggedIn,
              !s.isCharging,
              let t = s.timeRemainingMinutes,
              t > 5, t < 960,
              Date().timeIntervalSince(powerChangedAt) > 45
        else { return nil }
        return "\(t / 60):\(String(format: "%02d", t % 60)) remaining"
    }

    /// Estimates time remaining to reach the active Glide charge limit (not always 100%).
    var etaToLimit: String? {
        guard let est = etaMinutesAndTarget() else { return nil }
        return formatETA(minutes: est.minutes, target: est.target)
    }

    var compactETAToLimit: String? {
        guard let est = etaMinutesAndTarget() else { return nil }
        let h = est.minutes / 60
        let m = est.minutes % 60
        return h > 0 ? "\(h)h\(m)m" : "\(m)m"
    }

    private func etaMinutesAndTarget() -> (minutes: Int, target: Int)? {
        guard let s = snapshot, s.isPluggedIn, s.isCharging else { return nil }
        let defaults = UserDefaults.standard
        let primaryRaw = defaults.integer(forKey: "primaryChargeLimit")
        let primaryLimit = primaryRaw == 0 ? 80 : primaryRaw
        let targetLimit: Int
        if defaults.bool(forKey: "isTopUpActive") || defaults.integer(forKey: "calibrationPhase") == 1 {
            targetLimit = 100
        } else if defaults.bool(forKey: "isSmartPrecharging") {
            targetLimit = SmartChargingModel.shared.predictedChargeLevel ?? 100
        } else {
            targetLimit = primaryLimit
        }

        guard s.percent < targetLimit else { return nil }

        // If targeting 100% and macOS already gives a clean estimate, prefer it.
        if targetLimit == 100, let t = s.timeRemainingMinutes, t > 1, t < 600 {
            return (t, 100)
        }

        let maxMah = s.raw["AppleRawMaxCapacity"] ?? s.raw["BatteryData.FullChargeCapacity"] ?? 0
        let curMah = s.raw["AppleRawCurrentCapacity"] ?? 0
        let ampsMa = s.raw["Amperage"] ?? 0
        guard maxMah > 200, ampsMa > 80 else { return nil }

        let targetMah = Int(Double(maxMah) * Double(targetLimit) / 100.0)
        let neededMah = targetMah - curMah
        guard neededMah > 0 else { return nil }

        // Taper factor near 80%+ where CC/CV charging slows down
        let taper = targetLimit > 80 ? 1.18 : 1.0
        let minutes = max(1, Int((Double(neededMah) / Double(ampsMa) * 60.0 * taper).rounded()))
        guard minutes < 600 else { return nil }
        return (minutes, targetLimit)
    }

    private func formatETA(minutes: Int, target: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 {
            return "~\(h)h \(m)m to \(target)%"
        }
        return "~\(m)m to \(target)%"
    }
    
    func setUIVisibility(_ visible: Bool) {
        if isUIVisible == visible { return }
        isUIVisible = visible
        startPolling()
    }


    func start() {
        history = Self.loadHistory()
        shortTermHistory = Self.loadShortTermHistory()
        recentSessions = Self.loadSessions()
        checkAutoCalibration()
        refresh()
        startPolling()
    }

    
    private func startPolling() {
        pollingTask?.cancel()
        pollingTask = Task { @MainActor in
            while !Task.isCancelled {
                // Sleep for 10s if UI is visible, 60s if hidden to save battery
                let delay: UInt64 = isUIVisible ? 10 : 60
                try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
                if Task.isCancelled { break }
                refresh()
            }
        }
    }

    func refresh() {
        let s = BatteryReader.read()
        if s.isPluggedIn != lastPluggedIn {
            if let last = lastPluggedIn, last == true && s.isPluggedIn == false {
                SmartChargingModel.shared.recordUnplug(chargeLevel: s.percent)
                if UserDefaults.standard.bool(forKey: "isTopUpActive") {
                    UserDefaults.standard.set(false, forKey: "isTopUpActive")
                    UserDefaults.standard.set(false, forKey: "topUpNotified")
                    let primaryRaw = UserDefaults.standard.integer(forKey: "primaryChargeLimit")
                    let primary = primaryRaw == 0 ? 80 : primaryRaw
                    DaemonModel.shared?.setLimit(primary)
                }
            }
            lastPluggedIn = s.isPluggedIn
            powerChangedAt = Date()
        }
        if snapshot != s {
            snapshot = s
        }
        onUpdate?(s)
        logIfNeeded(s)
        updateChargingSession(s)
        handleSmartAlerts(s)
        
        handleHeatProtection(s)
        if !UserDefaults.standard.bool(forKey: "isHeatProtecting") {
            if handleCalibration(s) { return }
            if handleForceDischarge(s) { return }
            if handleTopUp(s) { return }
            if handleSmartCharging(s) { return }
            handleSailing(s)
        }
        
        manageMagSafeLED()
    }


    private func handleHeatProtection(_ s: BatterySnapshot) {
        let defaults = UserDefaults.standard
        let hpEnabled = defaults.bool(forKey: "heatProtectionEnabled")
        let isHeatProtecting = defaults.bool(forKey: "isHeatProtecting")
        
        if !hpEnabled {
            if isHeatProtecting {
                defaults.set(false, forKey: "isHeatProtecting")
            }
            return
        }
        
        let thresholdRaw = defaults.integer(forKey: "heatProtectionThreshold")
        let threshold = thresholdRaw == 0 ? 35 : thresholdRaw
        let currentTemp = s.temperatureC ?? 0
        let minPauseLimit = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 ? 60 : 20
        let pauseLimit = max(minPauseLimit, min(100, s.percent - (s.percent % 5)))
        
        if !isHeatProtecting {
            if currentTemp > Double(threshold) {
                defaults.set(true, forKey: "isHeatProtecting")
                DaemonModel.shared?.setLimit(pauseLimit, persist: false)
                
                Task { @MainActor in
                    NotificationManager.shared.sendNotification(
                        title: "Charging Paused",
                        body: "Battery temperature exceeded limit. Charging will resume once cooled down.",
                        identifier: "heatProtection"
                    )
                }
            }
        } else {
            // Cool down: Give it a 2-degree hysteresis so it doesn't bounce
            if currentTemp <= Double(threshold - 2) {
                defaults.set(false, forKey: "isHeatProtecting")
                
                Task { @MainActor in
                    NotificationManager.shared.sendNotification(
                        title: "Charging Resumed",
                        body: "Battery has cooled down.",
                        identifier: "heatProtection"
                    )
                }
                
                // Restoring the limit is handled seamlessly by handleSailing's failsafe on the next tick!
            } else {
                // Ensure the pause limit is maintained
                if let currentLimit = DaemonModel.shared?.limit, currentLimit != pauseLimit {
                    DaemonModel.shared?.setLimit(pauseLimit, persist: false)
                }
            }
        }
    }

    private func handleTopUp(_ s: BatterySnapshot) -> Bool {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "isTopUpActive") else { return false }

        if !s.isPluggedIn {
            defaults.set(false, forKey: "isTopUpActive")
            defaults.set(false, forKey: "topUpNotified")
            return false
        }

        if let currentLimit = DaemonModel.shared?.limit, currentLimit != 100 {
            DaemonModel.shared?.setLimit(100, persist: false)
        }

        if (s.isFull || s.percent >= 100), !defaults.bool(forKey: "topUpNotified") {
            defaults.set(true, forKey: "topUpNotified")
            Task { @MainActor in
                NotificationManager.shared.sendNotification(
                    title: "Top-Up Complete",
                    body: "Battery reached 100% — ready to unplug.",
                    identifier: "topUpComplete"
                )
            }
        }
        return true
    }
    
    private func handleSmartCharging(_ s: BatterySnapshot) -> Bool {
        let defaults = UserDefaults.standard
        let isEnabled = defaults.bool(forKey: "smartChargingEnabled")
        let isSmartPausing = defaults.bool(forKey: "isSmartPausing")
        let smartModel = SmartChargingModel.shared
        
        if !isEnabled {
            if isSmartPausing { defaults.set(false, forKey: "isSmartPausing") }
            if defaults.bool(forKey: "isSmartPrecharging") { defaults.set(false, forKey: "isSmartPrecharging") }
            return false
        }
        
        guard let targetDate = smartModel.predictedUnplugTime else {
            if isSmartPausing { defaults.set(false, forKey: "isSmartPausing") }
            if defaults.bool(forKey: "isSmartPrecharging") { defaults.set(false, forKey: "isSmartPrecharging") }
            return false
        }
        
        let timeRemaining = targetDate.timeIntervalSince(Date())
        let leadSeconds = smartModel.prechargeLeadSeconds
        let primaryLimitRaw = defaults.integer(forKey: "primaryChargeLimit")
        let primaryLimit = primaryLimitRaw == 0 ? 80 : primaryLimitRaw

        if !s.isPluggedIn {
            if isSmartPausing { defaults.set(false, forKey: "isSmartPausing") }
            if defaults.bool(forKey: "isSmartPrecharging") { defaults.set(false, forKey: "isSmartPrecharging") }
            let targetCharge = smartModel.predictedChargeLevel ?? 100
            if timeRemaining > 0 && timeRemaining <= leadSeconds && primaryLimit < targetCharge {
                let now = Date().timeIntervalSince1970
                let lastNotif = defaults.double(forKey: "lastSmartChargeNotification")
                if now - lastNotif > 43200 { // 12 hours
                    defaults.set(now, forKey: "lastSmartChargeNotification")
                    Task { @MainActor in
                        NotificationManager.shared.sendNotification(
                            title: "Plug in your Mac",
                            body: "Smart Charging is scheduled to begin now to reach \(targetCharge)%.",
                            identifier: "smartCharge_\(Int(now))"
                        )
                    }
                }
            }
            return false
        }
        
        if timeRemaining > leadSeconds {
            if defaults.bool(forKey: "isSmartPrecharging") { defaults.set(false, forKey: "isSmartPrecharging") }
            if s.percent >= primaryLimit {
                // We reached the user's base limit, pause there
                if !isSmartPausing {
                    defaults.set(true, forKey: "isSmartPausing")
                }
                if let currentLimit = DaemonModel.shared?.limit, currentLimit != primaryLimit {
                    DaemonModel.shared?.setLimit(primaryLimit)
                }
                return true
            } else {
                // Keep charging up to the primary limit
                if isSmartPausing {
                    defaults.set(false, forKey: "isSmartPausing")
                }
                return false // Let sailing or standard charging handle getting to primaryLimit
            }
        } else if timeRemaining > 0 {
            let targetCharge = smartModel.predictedChargeLevel ?? 100
            
            // If the user's base limit is already higher or equal to the target, do nothing.
            if primaryLimit >= targetCharge {
                if defaults.bool(forKey: "isSmartPrecharging") { defaults.set(false, forKey: "isSmartPrecharging") }
                return false
            }
            
            // Less than 1.5 hours away, charge to target
            if isSmartPausing {
                defaults.set(false, forKey: "isSmartPausing")
            }
            if !defaults.bool(forKey: "isSmartPrecharging") {
                defaults.set(true, forKey: "isSmartPrecharging")
            }
            if let currentLimit = DaemonModel.shared?.limit, currentLimit != targetCharge {
                DaemonModel.shared?.setLimit(targetCharge, persist: false)
            }
            return true
        } else {
            // Target passed
            if isSmartPausing {
                defaults.set(false, forKey: "isSmartPausing")
            }
            if defaults.bool(forKey: "isSmartPrecharging") {
                defaults.set(false, forKey: "isSmartPrecharging")
            }
            return false
        }
    }

    private func handleSailing(_ s: BatterySnapshot) {
        let defaults = UserDefaults.standard
        let sailingEnabled = defaults.bool(forKey: "sailingEnabled")
        let isSailing = defaults.bool(forKey: "isSailing")
        
        let primaryLimitRaw = defaults.integer(forKey: "primaryChargeLimit")
        let primaryLimit = primaryLimitRaw == 0 ? 80 : primaryLimitRaw

        if !sailingEnabled || primaryLimit >= 100 {
            if isSailing {
                defaults.set(false, forKey: "isSailing")
            }
            // Always ensure daemon matches user's primary limit when sailing is OFF
            if let currentLimit = DaemonModel.shared?.limit, currentLimit != primaryLimit {
                DaemonModel.shared?.setLimit(primaryLimit, persist: false)
            }
            return
        }

        let deltaRaw = defaults.integer(forKey: "sailingDelta")
        let configuredDelta = deltaRaw == 0 ? 5 : max(3, min(20, deltaRaw))
        let lowerLimitRaw = defaults.integer(forKey: "sailingLowerLimit")
        let expectedLower = max(20, primaryLimit - configuredDelta)
        let lowerLimit = lowerLimitRaw > 0 && lowerLimitRaw < primaryLimit
            ? lowerLimitRaw
            : expectedLower
        if lowerLimit == 0 || primaryLimit == 0 { return }

        if !isSailing {
            // Start sailing when battery reaches the user's primary limit
            if s.percent >= primaryLimit, lowerLimit < primaryLimit {
                defaults.set(true, forKey: "isSailing")
                DaemonModel.shared?.setLimit(lowerLimit, persist: false)
            } else {
                // Failsafe: Ensure daemon is targeting the primary limit to charge up
                if let currentLimit = DaemonModel.shared?.limit, currentLimit != primaryLimit {
                    DaemonModel.shared?.setLimit(primaryLimit, persist: false)
                }
            }
        } else {
            // Stop sailing when battery drains to the lower limit
            if s.percent <= lowerLimit {
                defaults.set(false, forKey: "isSailing")
                DaemonModel.shared?.setLimit(primaryLimit, persist: false)
            } else {
                // Failsafe: Ensure daemon is targeting the lower limit to discharge
                if let currentLimit = DaemonModel.shared?.limit, currentLimit != lowerLimit {
                    DaemonModel.shared?.setLimit(lowerLimit, persist: false)
                }
            }
        }
    }

    private func handleForceDischarge(_ s: BatterySnapshot) -> Bool {
        let defaults = UserDefaults.standard
        let fdEnabled = defaults.bool(forKey: "forceDischargeEnabled")
        let isForceDischarging = defaults.bool(forKey: "isForceDischarging")
        
        if !fdEnabled {
            if isForceDischarging {
                defaults.set(false, forKey: "isForceDischarging")
                DaemonModel.shared?.setForceDischarge(false)
            }
            return false
        }
        
        if s.percent <= 20 {
            defaults.set(false, forKey: "forceDischargeEnabled")
            if isForceDischarging {
                defaults.set(false, forKey: "isForceDischarging")
                DaemonModel.shared?.setForceDischarge(false)
            }
            return false
        }
        
        if !isForceDischarging {
            defaults.set(true, forKey: "isForceDischarging")
            DaemonModel.shared?.setForceDischarge(true)
        }
        
        return true
    }

    private func handleCalibration(_ s: BatterySnapshot) -> Bool {
        let defaults = UserDefaults.standard
        let phase = defaults.integer(forKey: "calibrationPhase") // 0=off, 1=charge, 2=discharge
        
        if phase == 0 {
            manageSleepAssertion(active: false)
            return false
        }
        
        manageSleepAssertion(active: true)
        
        if phase == 1 {
            // Phase 1: Charge to 100%
            if let currentLimit = DaemonModel.shared?.limit, currentLimit != 100 {
                DaemonModel.shared?.setLimit(100, persist: false)
            }
            
            if s.isFull || s.percent >= 100 {
                defaults.set(2, forKey: "calibrationPhase")
                DaemonModel.shared?.setForceDischarge(true)
            }
            return true
        }
        
        if phase == 2 {
            // Phase 2: Force Discharge to 10%
            if s.percent <= 10 {
                let primaryLimitRaw = defaults.integer(forKey: "primaryChargeLimit")
                let primaryLimit = primaryLimitRaw == 0 ? 80 : primaryLimitRaw
                
                defaults.set(0, forKey: "calibrationPhase")
                
                Task { @MainActor in
                    NotificationManager.shared.sendNotification(
                        title: "Calibration Complete",
                        body: "Your battery has been successfully calibrated.",
                        identifier: "calibrationComplete"
                    )
                }
                
                DaemonModel.shared?.setForceDischarge(false)
                DaemonModel.shared?.setLimit(primaryLimit)
            }
            return true
        }
        
        return false
    }

    private func manageSleepAssertion(active: Bool) {
        if active {
            if sleepAssertionID == 0 {
                IOPMAssertionCreateWithName(
                    kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "Glide Battery Calibration" as CFString,
                    &sleepAssertionID
                )
            }
        } else {
            if sleepAssertionID != 0 {
                IOPMAssertionRelease(sleepAssertionID)
                sleepAssertionID = 0
            }
        }
    }

    private func manageMagSafeLED() {
        let targetColor: Int
        if !LicenseManager.shared.isPro {
            targetColor = 0 // system default for Free tier
        } else {
            let defaults = UserDefaults.standard
            let storedMode = defaults.string(forKey: "magsafeLEDMode")
            let mode = storedMode ?? (defaults.bool(forKey: "magsafeLEDControlEnabled") ? "holdGreen" : "system")

            switch mode {
            case "off":
                targetColor = 3 // off
            case "holdGreen":
                let primaryRaw = defaults.integer(forKey: "primaryChargeLimit")
                let primaryLimit = primaryRaw == 0 ? 80 : primaryRaw
                let isHolding = (snapshot?.isPluggedIn == true) && (snapshot?.percent ?? 0) >= primaryLimit && primaryLimit < 100
                if defaults.bool(forKey: "isForceDischarging") || defaults.bool(forKey: "isSailing") || isHolding {
                    targetColor = 1 // green
                } else {
                    targetColor = 0 // system default
                }
            default:
                targetColor = 0 // system default
            }
        }

        if targetColor != lastSetLEDColor {
            lastSetLEDColor = targetColor
            DaemonModel.shared?.setMagSafeLED(targetColor)
        }
    }

    // MARK: - Live Charging Sessions & Smart Alerts

    private static let sessionsURL: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = support.appendingPathComponent("Glide", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("charging_sessions.json")
    }()

    private func updateChargingSession(_ s: BatterySnapshot) {
        let now = Date()
        let absWatts = max(0, s.watts ?? 0)
        let tempC = s.temperatureC

        if s.isPluggedIn && s.isCharging {
            lastChargingSampleAt = now
            if var active = currentSession {
                let point = SessionPoint(date: now, watts: absWatts, tempC: tempC, percent: s.percent)
                active.endPercent = s.percent
                if let tempC, tempC > active.peakTempC { active.peakTempC = tempC }
                if absWatts > active.peakWatts { active.peakWatts = absWatts }
                active.points.append(point)
                if active.points.count > 240 {
                    // Downsample by dropping every second older point while keeping endpoints
                    var trimmed: [SessionPoint] = []
                    for (idx, pt) in active.points.enumerated() where idx == 0 || idx == active.points.count - 1 || idx % 2 == 0 {
                        trimmed.append(pt)
                    }
                    active.points = trimmed
                }
                currentSession = active
            } else {
                let point = SessionPoint(date: now, watts: absWatts, tempC: tempC, percent: s.percent)
                currentSession = ChargingSession(
                    id: UUID(),
                    startedAt: now,
                    endedAt: nil,
                    startPercent: s.percent,
                    endPercent: s.percent,
                    peakTempC: tempC ?? 0,
                    peakWatts: absWatts,
                    points: [point]
                )
            }
        } else if var active = currentSession {
            let unplugged = !s.isPluggedIn
            let pausedLongEnough = (lastChargingSampleAt.map { now.timeIntervalSince($0) > 120 } ?? true)
            if unplugged || pausedLongEnough {
                active.endedAt = now
                active.endPercent = max(active.endPercent, s.percent)
                currentSession = nil
                lastChargingSampleAt = nil
                if active.points.count >= 2 {
                    recentSessions.insert(active, at: 0)
                    if recentSessions.count > 20 {
                        recentSessions = Array(recentSessions.prefix(20))
                    }
                    Self.saveSessions(recentSessions)
                }
            }
        }
    }

    private func handleSmartAlerts(_ s: BatterySnapshot) {
        let defaults = UserDefaults.standard

        // 1. Low battery unplugged alert
        if defaults.bool(forKey: "lowBatteryAlertEnabled") {
            let raw = defaults.integer(forKey: "lowBatteryAlertThreshold")
            let threshold = raw == 0 ? 20 : max(10, min(35, raw))
            if s.isPluggedIn || s.percent >= threshold + 5 {
                lowBatteryAlertSent = false
            } else if !lowBatteryAlertSent && s.percent <= threshold {
                lowBatteryAlertSent = true
                Task { @MainActor in
                    NotificationManager.shared.sendNotification(
                        title: "Low Battery (\(s.percent)%)",
                        body: "Unplugged battery dropped below your \(threshold)% alert threshold.",
                        identifier: "lowBatteryAlert"
                    )
                }
            }
        } else {
            lowBatteryAlertSent = false
        }

        // 2. Thermal alert (works even on battery power)
        if defaults.bool(forKey: "thermalAlertEnabled"), let tempC = s.temperatureC {
            let raw = defaults.integer(forKey: "thermalAlertThreshold")
            let threshold = raw == 0 ? 40 : max(35, min(45, raw))
            if tempC <= Double(threshold - 2) {
                thermalAlertSent = false
            } else if !thermalAlertSent && tempC >= Double(threshold) {
                thermalAlertSent = true
                let unit = defaults.string(forKey: "temperatureUnit") ?? "C"
                let display = unit == "F"
                    ? String(format: "%.1f°F", tempC * 9.0 / 5.0 + 32.0)
                    : String(format: "%.1f°C", tempC)
                Task { @MainActor in
                    NotificationManager.shared.sendNotification(
                        title: "High Battery Temperature",
                        body: "Battery reached \(display). Consider letting your Mac cool down.",
                        identifier: "thermalAlert"
                    )
                }
            }
        } else {
            thermalAlertSent = false
        }
    }

    func clearSessions() {
        recentSessions = []
        try? FileManager.default.removeItem(at: Self.sessionsURL)
    }

    private static func loadSessions() -> [ChargingSession] {
        guard FileManager.default.fileExists(atPath: sessionsURL.path),
              let data = try? Data(contentsOf: sessionsURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ChargingSession].self, from: data)) ?? []
    }

    private static func saveSessions(_ sessions: [ChargingSession]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(sessions) else { return }
        try? data.write(to: sessionsURL, options: .atomic)
    }

    // MARK: - History Persistence

    private static let historyURL: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = support.appendingPathComponent("Glide", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }()


    private func logIfNeeded(_ s: BatterySnapshot) {
        // Short-term logging (every 2 minutes)
        if let lastShort = shortTermHistory.last {
            if Date().timeIntervalSince(lastShort.date) > 120 {
                shortTermHistory.append(ShortTermBatteryEntry(date: Date(), percent: s.percent))
                // Prune older than 24 hours
                let cutoff = Date().addingTimeInterval(-24 * 3600)
                shortTermHistory = shortTermHistory.filter { $0.date >= cutoff }
                saveShortTermHistory()
            }
        } else {
            shortTermHistory.append(ShortTermBatteryEntry(date: Date(), percent: s.percent))
            saveShortTermHistory()
        }

        // Long-term logging
        guard let health = s.healthPercent else { return }

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())

        // Only log once per day
        if let last = history.last, cal.isDate(last.date, inSameDayAs: today) {
            return
        }

        recordLongTermHistory(health: health, cycles: s.cycleCount, snapshot: s)
    }

    private func recordLongTermHistory(health: Int, cycles: Int, snapshot: BatterySnapshot) {
        let previousHealth = history.last?.healthPercent
        let maxCapacity = snapshot.raw["AppleRawMaxCapacity"] ?? snapshot.raw["BatteryData.FullChargeCapacity"]
        let designCapacity = snapshot.raw["DesignCapacity"] ?? snapshot.raw["BatteryData.DesignCapacity"]
        
        let entry = BatteryHistoryEntry(
            date: Date(),
            healthPercent: health,
            cycleCount: cycles,
            maxCapacity: maxCapacity,
            designCapacity: designCapacity
        )
        history.append(entry)
        Self.saveHistory(history)

        if UserDefaults.standard.bool(forKey: "healthDropAlertEnabled"),
           let prev = previousHealth, health < prev {
            Task { @MainActor in
                NotificationManager.shared.sendNotification(
                    title: "Battery Health Updated",
                    body: "Health moved from \(prev)% to \(health)% at \(cycles) cycles.",
                    identifier: "healthDropAlert_\(health)"
                )
            }
        }
    }


    private static func loadShortTermHistory() -> [ShortTermBatteryEntry] {
        guard let data = UserDefaults.standard.data(forKey: "glideShortTermHistory"),
              let decoded = try? JSONDecoder().decode([ShortTermBatteryEntry].self, from: data) else {
            return []
        }
        return decoded
    }

    private func saveShortTermHistory() {
        if let encoded = try? JSONEncoder().encode(shortTermHistory) {
            UserDefaults.standard.set(encoded, forKey: "glideShortTermHistory")
        }
    }

    private static func loadHistory() -> [BatteryHistoryEntry] {
        guard FileManager.default.fileExists(atPath: historyURL.path),
              let data = try? Data(contentsOf: historyURL)
        else { return [] }
        
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        
        guard let entries = try? decoder.decode([BatteryHistoryEntry].self, from: data) else { return [] }
        return entries
    }

    private static func saveHistory(_ entries: [BatteryHistoryEntry]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entries) else { return }
        try? data.write(to: historyURL, options: .atomic)
    }

    /// Merges imported CSV entries by calendar day and persists them sorted chronologically.
    @discardableResult
    func importHistory(entries incoming: [BatteryHistoryEntry]) -> Int {
        guard !incoming.isEmpty else { return 0 }
        let cal = Calendar.current
        var byDay: [Date: BatteryHistoryEntry] = [:]
        for existing in history {
            byDay[cal.startOfDay(for: existing.date)] = existing
        }
        var addedOrUpdated = 0
        for entry in incoming {
            let day = cal.startOfDay(for: entry.date)
            if byDay[day] == nil || (byDay[day]?.date ?? .distantPast) <= entry.date {
                byDay[day] = entry
                addedOrUpdated += 1
            }
        }
        history = byDay.values.sorted { $0.date < $1.date }
        Self.saveHistory(history)
        return addedOrUpdated
    }

    private func checkAutoCalibration() {
        let defaults = UserDefaults.standard
        let lastCal = defaults.double(forKey: "lastCalibrationDate")
        let lastNotif = defaults.double(forKey: "lastCalibrationNotification")
        
        let now = Date().timeIntervalSince1970
        
        if lastCal == 0 {
            defaults.set(now, forKey: "lastCalibrationDate")
            return
        }
        
        // 30 days = 2592000 seconds
        let threshold: TimeInterval = 2592000
        
        if now - lastCal > threshold {
            if now - lastNotif > 86400 {
                defaults.set(now, forKey: "lastCalibrationNotification")
                DispatchQueue.main.async {
                    NotificationManager.shared.sendNotification(
                        title: "Battery Calibration Recommended",
                        body: "It has been over a month since your last calibration. Calibrating your battery helps maintain accurate capacity readings.",
                        identifier: "cal_invite_\(Int(now))",
                        categoryIdentifier: "CALIBRATION_INVITE"
                    )
                }
            }
        }
    }
}
