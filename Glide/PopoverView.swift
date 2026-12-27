import SwiftUI
import AppKit
import GlideCore

extension Notification.Name {
    static let glideRepairHelper = Notification.Name("glideRepairHelper")
}

// MARK: - Theme

enum GlideTheme {
    static let signalGreen  = Color(nsColor: .systemGreen)
    static let signalRed    = Color(nsColor: .systemRed)
    static let orange       = Color(nsColor: .systemOrange)
    static let blue         = Color(nsColor: .systemBlue)
    static let teal         = Color(nsColor: .systemTeal)
    static let pink         = Color(nsColor: .systemPink)
    static let purple       = Color(nsColor: .systemPurple)

    static let cardFill     = Color.white.opacity(0.06)
    static let cardStroke   = Color.white.opacity(0.10)
}

// MARK: - Glass Card

struct GlassCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(GlideTheme.cardStroke, lineWidth: 0.5)
            )
    }
}

extension View {
    func glassCard() -> some View { modifier(GlassCard()) }
}

// MARK: - PopoverView

enum GlideTab: String, CaseIterable {
    case battery, history, settings

    var icon: String {
        switch self {
        case .battery: return "bolt.fill"
        case .history: return "chart.xyaxis.line"
        case .settings: return "gearshape.fill"
        }
    }
}

struct PopoverView: View {
    @EnvironmentObject var model: BatteryModel
    @EnvironmentObject var daemon: DaemonModel
    @Environment(\.openWindow) private var openWindow
    
    @ObservedObject private var license = LicenseManager.shared
    @ObservedObject private var smartCharging = SmartChargingModel.shared
    @ObservedObject private var sparkle = SparkleManager.shared

    @State private var draggingLimit: Double?
    @State private var selectedTab: GlideTab = .battery
    @State private var draggingHeatThreshold: Double?
    @State private var showActivationSheet: Bool = false

    @AppStorage("sailingEnabled") private var sailingEnabled: Bool = false
    @AppStorage("sailingLowerLimit") private var sailingLowerLimit: Int = 75
    @AppStorage("sailingDelta") private var sailingDelta: Int = 5
    @AppStorage("isSailing") private var isSailing: Bool = false
    @AppStorage("smartChargingEnabled") private var smartChargingEnabled: Bool = false
    @AppStorage("isSmartPausing") private var isSmartPausing: Bool = false
    @AppStorage("isSmartPrecharging") private var isSmartPrecharging: Bool = false
    @AppStorage("heatProtectionEnabled") private var heatProtectionEnabled: Bool = false
    @AppStorage("heatProtectionThreshold") private var heatProtectionThreshold: Int = 35
    @AppStorage("temperatureUnit") private var temperatureUnit: String = "C"
    @AppStorage("isCompactMode") private var isCompactMode: Bool = false
    @AppStorage("forceDischargeEnabled") private var forceDischargeEnabled: Bool = false
    @AppStorage("isForceDischarging") private var isForceDischarging: Bool = false
    @AppStorage("isTopUpActive") private var isTopUpActive: Bool = false
    @AppStorage("calibrationPhase") private var calibrationPhase: Int = 0
    @AppStorage("primaryChargeLimit") private var primaryChargeLimit: Int = 80
    var body: some View {
        VStack(spacing: 0) {
                tabBar
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 4)

                switch selectedTab {
                case .battery:
                    batteryTab
                case .history:
                    HistoryView()
                case .settings:
                    SettingsView()
                }
            }
        .frame(width: 320, height: 520)
        .preferredColorScheme(.dark)
        .overlay {
            if showActivationSheet {
                Color.black.opacity(0.5)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation { showActivationSheet = false }
                    }

                LicenseActivationView(onDismiss: {
                    withAnimation { showActivationSheet = false }
                })
                .background(Color(NSColor.windowBackgroundColor))
                .cornerRadius(12)
                .shadow(radius: 20)
                .padding(20)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: showActivationSheet)
        .onAppear { daemon.connect() }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("ResetToBatteryTab"))) { _ in
            selectedTab = .battery
        }
    }

    // MARK: - Tab Bar

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(GlideTab.allCases, id: \.rawValue) { tab in
                Button {
                    withAnimation(.spring(duration: 0.25)) { selectedTab = tab }
                } label: {
                    Image(systemName: tab.icon)
                        .font(.body.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .contentShape(Rectangle())
                        .background(
                            Capsule()
                                .fill(selectedTab == tab ? Color.white.opacity(0.12) : Color.clear)
                        )
                        .overlay(
                            Capsule()
                                .stroke(selectedTab == tab ? Color.white.opacity(0.15) : Color.clear, lineWidth: 0.5)
                        )
                        .foregroundStyle(selectedTab == tab ? .primary : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.white.opacity(0.04))
        .clipShape(Capsule())
    }

    // MARK: - Battery Tab

    private var batteryTab: some View {
        ScrollView(showsIndicators: false) {
            if let s = model.snapshot {
                VStack(alignment: .leading, spacing: 14) {
                    header(s)
                    limitSection(s)
                    profileBar
                    
                    Button {
                        withAnimation(.spring(duration: 0.3)) {
                            isCompactMode.toggle()
                        }
                    } label: {
                        HStack {
                            Text(isCompactMode ? "Show Advanced Features" : "Hide Advanced Features")
                                .font(.caption.weight(.medium))
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.bold))
                                .rotationEffect(.degrees(isCompactMode ? 0 : 180))
                        }
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.03))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    
                    if !isCompactMode {
                        chargingFeaturesSection
                        statsSection(s)
                        footer
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 16)
            } else {
                VStack {
                    Spacer()
                    ProgressView("Reading battery…")
                        // .controlSize(.small) removed
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(height: 440)
            }
        }
    }

    // MARK: - Header

    private func header(_ s: BatterySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(s.percent)")
                        .font(.system(size: 64, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("%")
                        .font(.title.weight(.bold))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 8) {
                    powerDrawPill(s)
                    stateLabel(s)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Color.black.opacity(0.25))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
            )
            powerFlowStrip(s)
            batteryBar(s)
        }
    }

    @ViewBuilder
    private func powerFlowStrip(_ s: BatterySnapshot) -> some View {
        let adapterW = s.isPluggedIn ? (s.adapterWatts ?? 0.0) : 0.0
        let systemW = s.systemWatts ?? (s.isPluggedIn ? adapterW : abs(s.watts ?? 0.0))
        let targetLimit = isTopUpActive ? 100 : primaryChargeLimit
        let activeSailing = isSailing && sailingEnabled && targetLimit < 100
        let isHolding = s.isPluggedIn && ((s.percent >= targetLimit && targetLimit < 100) || activeSailing)
        let rawBatW = s.watts ?? 0.0
        let batW = (isHolding && rawBatW > 0) ? 0.0 : rawBatW

        if s.adapterWatts != nil || s.systemWatts != nil || s.watts != nil {
            HStack(spacing: 0) {
                flowCell(label: "Adapter", value: String(format: "%.0fW", adapterW), color: adapterW > 0.5 ? GlideTheme.signalGreen : .secondary)
                Spacer()
                flowCell(label: "System", value: String(format: "%.0fW", systemW), color: GlideTheme.teal)
                Spacer()
                flowCell(label: "Battery", value: String(format: "%@%.0fW", batW > 0.4 ? "+" : (batW < -0.4 ? "−" : ""), abs(batW)), color: batW > 0.4 ? GlideTheme.signalGreen : (batW < -0.4 ? GlideTheme.signalRed : .secondary))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.white.opacity(0.06), lineWidth: 0.5)
            )
        }
    }

    private func flowCell(label: String, value: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
    }

    @AppStorage("isHeatProtecting") private var isHeatProtecting: Bool = false

    @ViewBuilder
    private func stateLabel(_ s: BatterySnapshot) -> some View {
        let targetLimit = isTopUpActive ? 100 : primaryChargeLimit
        let isAtOrAboveLimit = s.isPluggedIn && s.percent >= targetLimit && targetLimit < 100

        Group {
            if isHeatProtecting {
                statePill("Cooling", icon: "thermometer.sun.fill", color: GlideTheme.signalRed)
            } else if calibrationPhase != 0 {
                statePill("Calibrating", icon: "arrow.triangle.2.circlepath", color: GlideTheme.purple)
            } else if isForceDischarging {
                statePill("Discharging", icon: "bolt.slash.fill", color: GlideTheme.signalRed)
            } else if isTopUpActive && s.isPluggedIn {
                statePill("Top-Up", icon: "arrow.up.circle.fill", color: GlideTheme.teal)
            } else if isSmartPrecharging {
                statePill("Smart Charging", icon: "brain.head.profile", color: GlideTheme.purple)
            } else if isSmartPausing {
                statePill("Smart Paused", icon: "brain.head.profile", color: GlideTheme.purple)
            } else if isSailing && sailingEnabled && targetLimit < 100 {
                statePill("Sailing", icon: "wind", color: GlideTheme.blue)
            } else if isAtOrAboveLimit {
                statePill("Holding", icon: "pause.fill", color: GlideTheme.orange)
            } else if s.isCharging || (s.isPluggedIn && s.percent < targetLimit) {
                statePill("Charging", icon: "bolt.fill", color: GlideTheme.signalGreen)
            } else if s.isFull {
                statePill("Full", icon: "checkmark", color: .secondary)
            } else {
                statePill("On Battery", icon: batteryIcon(s), color: .secondary)
            }
        }
    }

    @ViewBuilder
    private func powerDrawPill(_ s: BatterySnapshot) -> some View {
        if let watts = s.watts {
            let targetLimit = isTopUpActive ? 100 : primaryChargeLimit
            let activeSailing = isSailing && sailingEnabled && targetLimit < 100
            let isAtOrAboveLimit = s.isPluggedIn && ((s.percent >= targetLimit && targetLimit < 100) || activeSailing)
            let displayWatts = (isAtOrAboveLimit && watts > 0) ? 0.0 : watts
            if abs(displayWatts) < 0.2 {
                statePill("0.0 W", icon: "minus", color: .secondary)
            } else {
                let isDischarging = displayWatts < 0
                let color = isDischarging ? GlideTheme.signalRed : GlideTheme.signalGreen
                let icon = isDischarging ? "arrow.down.forward" : "arrow.up.right"
                statePill(String(format: "%.1f W", abs(displayWatts)), icon: icon, color: color)
            }
        } else {
            statePill("— W", icon: "bolt.fill", color: .secondary)
        }
    }

    private func statePill(_ text: String, icon: String, color: Color, pulse: Bool = false) -> some View {
        Label(text, systemImage: icon)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(color.opacity(0.18))
            .clipShape(Capsule())
            
    }

    private func batteryIcon(_ s: BatterySnapshot) -> String {
        switch s.percent {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default:    return "battery.100"
        }
    }

    private func batteryBar(_ s: BatterySnapshot) -> some View {
        let targetLimit = (isSmartPrecharging || isTopUpActive) ? 100 : primaryChargeLimit
        let isEffectivelyCharging = s.isCharging || (s.isPluggedIn && s.percent < targetLimit)
        
        let limitGradient = LinearGradient(
            stops: [
                Gradient.Stop(color: GlideTheme.signalGreen, location: 0.0),
                Gradient.Stop(color: GlideTheme.signalGreen, location: 0.6),
                Gradient.Stop(color: GlideTheme.orange, location: 0.8),
                Gradient.Stop(color: GlideTheme.signalRed, location: 1.0)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )



        return VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08)).frame(height: 12)

                    if isEffectivelyCharging {
                        limitGradient
                            .mask(
                                ZStack(alignment: .leading) {
                                    Capsule().frame(width: max(0, geo.size.width * CGFloat(s.percent) / 100))
                                    Color.clear
                                }
                            )
                            .frame(height: 12)
                    } else {
                        Capsule()
                            .fill(Color.orange.opacity(0.85))
                            .frame(width: max(0, geo.size.width * CGFloat(s.percent) / 100), height: 12)
                    }

                    let limit = (isSmartPrecharging || isTopUpActive) ? 100 : primaryChargeLimit
                    if sailingEnabled && !isSmartPrecharging && !isTopUpActive && limit < 100 {
                        let lower = max(20, limit - max(3, min(20, sailingDelta)))
                        let startX = geo.size.width * CGFloat(lower) / 100
                        let bandW = max(0, geo.size.width * CGFloat(limit - lower) / 100)
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(GlideTheme.blue.opacity(0.45))
                            .frame(width: bandW, height: 14)
                            .offset(x: startX)
                    }
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color.white)
                        .frame(width: 3, height: 18)
                        .offset(x: geo.size.width * CGFloat(limit) / 100 - 1.5)
                }
            }
            .frame(height: 18)

            HStack {
                let limit = isTopUpActive ? 100 : (isSmartPrecharging ? (smartCharging.predictedChargeLevel ?? 100) : primaryChargeLimit)
                let isHoldingOnAC = s.isPluggedIn && !isSmartPrecharging && !isTopUpActive && s.percent >= limit && limit < 100
                let lower = max(20, limit - max(3, min(20, sailingDelta)))

                if let eta = model.etaToLimit {
                    Text(eta)
                        .foregroundStyle(GlideTheme.signalGreen)
                } else if let tr = model.timeRemaining {
                    Text(tr)
                } else if isSailing && s.isPluggedIn {
                    Text("AC Passthrough")
                        .foregroundStyle(GlideTheme.blue)
                } else if isHoldingOnAC {
                    Text("AC Passthrough")
                        .foregroundStyle(GlideTheme.orange)
                } else {
                    Text(s.isPluggedIn ? "Power Adapter" : "Battery")
                }
                Spacer()
                if isTopUpActive {
                    Text("Top-Up 100%")
                } else if isSailing && s.isPluggedIn {
                    Text("Recharges at \(lower)%")
                } else {
                    Text("Limit \(limit)%")
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Charge Limit

    private func limitSection(_ s: BatterySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            let limit = primaryChargeLimit
            let displayLimit = isSmartPrecharging ? (smartCharging.predictedChargeLevel ?? 100) : limit
            
            HStack {
                Label(isSmartPrecharging ? "Smart Limit" : "Charge Limit", systemImage: isSmartPrecharging ? "brain.head.profile" : "battery.100.bolt")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(displayLimit)%")
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(isSmartPrecharging ? GlideTheme.purple : GlideTheme.signalGreen)
            }

            ThickSlider(
                value: Binding(
                    get: { isSmartPrecharging ? Double(displayLimit) : (draggingLimit ?? Double(limit)) },
                    set: { draggingLimit = $0 }
                ),
                range: 60...100,
                step: 5,
                fillStyle: AnyShapeStyle(
                    LinearGradient(
                        stops: [
                            Gradient.Stop(color: GlideTheme.signalGreen, location: 0.0),
                            Gradient.Stop(color: GlideTheme.orange, location: 0.5),
                            Gradient.Stop(color: GlideTheme.signalRed, location: 1.0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                ),
                onEditingChanged: { editing in
                    if isSmartPrecharging { return }
                    if !editing, let v = draggingLimit {
                        draggingLimit = nil
                        let newLimit = Int(v)
                        if isTopUpActive {
                            isTopUpActive = false
                            UserDefaults.standard.set(false, forKey: "topUpNotified")
                        }
                        if isSailing { isSailing = false }
                        UserDefaults.standard.removeObject(forKey: "activeProfile")
                        primaryChargeLimit = newLimit
                        sailingLowerLimit = max(20, newLimit - max(3, min(20, sailingDelta)))
                        daemon.setLimit(newLimit, persist: true)
                    }
                }
            )
            .disabled(isSmartPrecharging)
            .opacity(isSmartPrecharging ? 0.6 : 1.0)

            // Preset capsules
            HStack(spacing: 6) {
                ForEach([60, 70, 80, 90, 100], id: \.self) { p in
                    Button { 
                        if !isSmartPrecharging {
                            if isTopUpActive {
                                isTopUpActive = false
                                UserDefaults.standard.set(false, forKey: "topUpNotified")
                            }
                            if isSailing { isSailing = false }
                            UserDefaults.standard.removeObject(forKey: "activeProfile")
                            primaryChargeLimit = p
                            sailingLowerLimit = max(20, p - max(3, min(20, sailingDelta)))
                            daemon.setLimit(p, persist: true)
                        }
                    } label: {
                        Text("\(p)%")
                            .font(.footnote.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(p == displayLimit ? (isSmartPrecharging ? GlideTheme.purple.opacity(0.15) : Color.white.opacity(0.15)) : Color.white.opacity(0.04))
                            )
                            .overlay(
                                Capsule()
                                    .stroke(p == displayLimit ? (isSmartPrecharging ? GlideTheme.purple.opacity(0.2) : Color.white.opacity(0.2)) : Color.clear, lineWidth: 0.5)
                            )
                            .foregroundStyle(p == displayLimit ? (isSmartPrecharging ? GlideTheme.purple : .primary) : .secondary)
                    }
                    .buttonStyle(.plain)
                    .disabled(isSmartPrecharging)
                }
            }

            if primaryChargeLimit < 100 && calibrationPhase == 0 && !isSmartPrecharging && s.isPluggedIn {
                    Button {
                        withAnimation(.spring(duration: 0.2)) {
                            if isTopUpActive {
                                isTopUpActive = false
                                UserDefaults.standard.set(false, forKey: "topUpNotified")
                                daemon.setLimit(primaryChargeLimit, persist: true)
                            } else {
                                isTopUpActive = true
                                isSailing = false
                                UserDefaults.standard.set(false, forKey: "topUpNotified")
                                daemon.setLimit(100, persist: false)
                            }
                        }
                    } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isTopUpActive ? "xmark.circle.fill" : "arrow.up.circle.fill")
                            .font(.caption.weight(.semibold))
                        Text(isTopUpActive ? "Cancel Top-Up · Back to \(primaryChargeLimit)%" : "Charge to 100% once")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(isTopUpActive ? GlideTheme.orange : GlideTheme.teal)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background((isTopUpActive ? GlideTheme.orange : GlideTheme.teal).opacity(0.12))
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .stroke((isTopUpActive ? GlideTheme.orange : GlideTheme.teal).opacity(0.25), lineWidth: 0.5)
                    )
                }
                .buttonStyle(.plain)
            }

            if !daemon.isConnected {
                HStack {
                    Spacer()
                    Button {
                        NSLog("[Glide] Repair button tapped")
                        NotificationCenter.default.post(name: .glideRepairHelper, object: nil)
                    } label: {
                        Label("Daemon offline - Click to Repair", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(GlideTheme.signalRed)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 12)
                            .background(GlideTheme.signalRed.opacity(0.15))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                .padding(.top, 4)
            }

            if let err = daemon.lastError {
                Text(err).font(.footnote).foregroundStyle(GlideTheme.signalRed)
            }
        }
        .glassCard()
    }

    private var profileBar: some View {
        let profiles = license.isPro ? GlideProfile.allCases : GlideProfile.freeCases
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(Array(profiles.prefix(3))) { profile in
                    profilePill(profile, fillWidth: true)
                }
            }
            if profiles.count > 3 {
                HStack(spacing: 6) {
                    Spacer(minLength: 0)
                    ForEach(Array(profiles.dropFirst(3))) { profile in
                        profilePill(profile, fillWidth: false)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func profilePill(_ profile: GlideProfile, fillWidth: Bool) -> some View {
        let cfg = profile.config
        let isActive: Bool = {
            if cfg.topUp { return isTopUpActive }
            return !isTopUpActive && primaryChargeLimit == cfg.limit && UserDefaults.standard.string(forKey: "activeProfile") == profile.rawValue
        }()
        return Button {
            withAnimation(.spring(duration: 0.2)) {
                profile.apply()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: profile.icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(profile.displayName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .frame(maxWidth: fillWidth ? .infinity : nil)
            .padding(.horizontal, fillWidth ? 0 : 12)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(isActive ? Color.white.opacity(0.16) : Color.white.opacity(0.04))
            )
            .overlay(
                Capsule()
                    .stroke(isActive ? Color.white.opacity(0.22) : Color.white.opacity(0.06), lineWidth: 0.5)
            )
            .foregroundStyle(isActive ? .primary : .secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Stats

    private func statsSection(_ s: BatterySnapshot) -> some View {
        VStack(spacing: 0) {
            statRow(icon: "arrow.triangle.2.circlepath",
                    iconColor: GlideTheme.teal,
                    label: "Cycle Count",
                    value: "\(s.cycleCount)")
            statDivider
            statRow(icon: "heart.fill",
                    iconColor: GlideTheme.pink,
                    label: "Battery Health",
                    value: s.healthPercent.map { "\($0)%" } ?? "—")
            statDivider
            let tempVal = temperatureUnit == "F" ? (s.temperatureC ?? 0) * 9/5 + 32 : (s.temperatureC ?? 0)
            let tempStr = s.temperatureC != nil ? String(format: "%.1f °%@", tempVal, temperatureUnit) : "—"
            
            statRow(icon: "thermometer.medium",
                    iconColor: GlideTheme.orange,
                    label: "Temperature",
                    value: tempStr)
        }
        .glassCard()
    }

    private func statRow(icon: String, iconColor: Color, label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.medium))
                .foregroundStyle(iconColor)
                .frame(width: 28, height: 28)
                .background(iconColor.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(label)
                .font(.subheadline)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .padding(.vertical, 6)
    }

    private var statDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.06))
            .frame(height: 0.5)
            .padding(.leading, 40)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            Text("Glide \(GlideCore.version)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.tertiary)
            Spacer()
            if let updateVersion = sparkle.availableUpdateVersion {
                Button {
                    sparkle.checkForUpdates()
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(GlideTheme.blue)
                            .frame(width: 6, height: 6)
                        Text("Update \(updateVersion)")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(GlideTheme.blue)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(GlideTheme.blue.opacity(0.14))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 5) {
                    Circle()
                        .fill(daemon.limit != nil ? GlideTheme.signalGreen : GlideTheme.signalRed)
                        .frame(width: 6, height: 6)
                    Text(daemon.limit != nil ? "Connected" : "Disconnected")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
            Button {
                NSApp.terminate(nil)
            } label: {
                Text("Quit")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.08), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.06), lineWidth: 0.5)
        )
    }

    // MARK: - Charging Features

    private var chargingFeaturesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("CHARGING FEATURES")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                
                if !license.isPro {
                    Text("PRO")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(GlideTheme.pink)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(GlideTheme.pink.opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 4))

                    Spacer()

                    Button(license.canStartTrial ? "Try 7d Free" : "Unlock Pro") {
                        withAnimation { showActivationSheet = true }
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(license.canStartTrial ? GlideTheme.signalGreen : GlideTheme.pink)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background((license.canStartTrial ? GlideTheme.signalGreen : GlideTheme.pink).opacity(0.14))
                    .clipShape(Capsule())
                    .buttonStyle(.plain)
                } else if case .trial(let daysLeft) = license.status {
                    Text("TRIAL · \(daysLeft)D LEFT")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(GlideTheme.signalGreen)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(GlideTheme.signalGreen.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 4))

                    Spacer()

                    Button("Activate") {
                        withAnimation { showActivationSheet = true }
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 4)

            VStack(spacing: 0) {
                // Smart Charging
                featureToggleRow(
                    icon: "brain.head.profile",
                    iconColor: GlideTheme.purple,
                    label: "Smart Charging",
                    subtitle: "Automated schedule",
                    isOn: $smartChargingEnabled
                )
                
                if smartChargingEnabled {
                    Button {
                        NotificationCenter.default.post(name: NSNotification.Name("OpenDashboard"), object: nil)
                        NSApp.activate(ignoringOtherApps: true)
                    } label: {
                        HStack {
                            Spacer()
                            Text("Configure")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                        }
                        .foregroundStyle(GlideTheme.purple)
                        .padding(.vertical, 8)
                        .background(Color.black.opacity(0.25))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
                        )
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 8)
                    .padding(.top, 4)
                    if let predictedTime = smartCharging.predictedUnplugTime {
                        let percent = model.snapshot?.percent ?? 0
                        let targetLimit = smartCharging.predictedChargeLevel ?? 100
                        let isCharging = model.snapshot?.isCharging == true
                        let sourceLabel = smartCharging.predictionSource == .manual ? "Manual" : "Learned"
                        
                        VStack(spacing: 4) {
                            Text("Next charge (\(sourceLabel)):")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            
                            Text(nextChargeString(for: predictedTime, level: targetLimit))
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .font(.subheadline.weight(.semibold))

                            if let start = smartCharging.prechargeStartTime, start > Date() {
                                Text("Holds at \(primaryChargeLimit)% until \(shortClock(start))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            
                            if isCharging && percent < targetLimit {
                                let minutes = model.snapshot?.timeRemainingMinutes ?? 0
                                let hrs = minutes / 60
                                let mins = minutes % 60
                                let timeStr = percent == 99 ? "2-3m" : (hrs > 0 ? "\(hrs)h \(mins)m" : "\(mins)m")
                                
                                if percent == 99 || minutes > 0 {
                                    Text("Approx \(timeStr) to reach target")
                                        .font(.footnote.weight(.medium))
                                        .foregroundStyle(.secondary)
                                }
                            } else if percent >= targetLimit {
                                HStack(spacing: 4) {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9))
                                    Text("Target reached")
                                        .font(.footnote.weight(.medium))
                                }
                                .foregroundStyle(GlideTheme.signalGreen)
                            }
                        }
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(Color.black.opacity(0.25))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
                        )
                        .padding(.top, 4)
                        .padding(.bottom, 4)
                    } else {
                        HStack {
                            Text("Learning your schedule...")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(GlideTheme.purple.opacity(0.9))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(GlideTheme.purple.opacity(0.15))
                                .clipShape(Capsule())
                        }
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 4)
                    }
                }
                
                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 0.5)
                    .padding(.leading, 40)

                // Sailing Mode
                featureToggleRow(
                    icon: "wind",
                    iconColor: GlideTheme.blue,
                    label: "Sailing Mode",
                    subtitle: isSailing
                        ? "Passthrough · recharges at \(max(20, primaryChargeLimit - max(3, min(20, sailingDelta))))%"
                        : "Holds until battery drops below range",
                    isOn: $sailingEnabled
                )
                
                if sailingEnabled {
                    Rectangle()
                        .fill(Color.white.opacity(0.06))
                        .frame(height: 0.5)
                        .padding(.leading, 40)

                    VStack(spacing: 8) {
                        HStack {
                            Spacer().frame(width: 40)
                            Text("Range \(max(20, primaryChargeLimit - sailingDelta))% – \(primaryChargeLimit)%")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(GlideTheme.blue)
                            Spacer()
                            Stepper(
                                "",
                                value: Binding(
                                    get: { max(3, min(20, sailingDelta)) },
                                    set: { val in
                                        sailingDelta = val
                                        sailingLowerLimit = max(20, primaryChargeLimit - val)
                                    }
                                ),
                                in: 3...20,
                                step: 1
                            )
                            .labelsHidden()
                            .controlSize(.small)
                        }

                        HStack {
                            Spacer().frame(width: 40)
                            HStack(spacing: 0) {
                                ForEach([5, 10, 15], id: \.self) { delta in
                                    Button {
                                        withAnimation(.spring(duration: 0.2)) {
                                            sailingDelta = delta
                                            sailingLowerLimit = max(20, primaryChargeLimit - delta)
                                        }
                                    } label: {
                                        Text("−\(delta)%")
                                            .font(.caption.weight(.semibold))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 5)
                                            .background(
                                                Capsule()
                                                    .fill(sailingDelta == delta ? GlideTheme.blue : Color.clear)
                                            )
                                            .foregroundStyle(sailingDelta == delta ? .white : .secondary)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(3)
                            .background(Color.white.opacity(0.08))
                            .clipShape(Capsule())
                        }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                    .onChange(of: primaryChargeLimit) { _, newLimit in
                        sailingLowerLimit = max(20, newLimit - max(3, min(20, sailingDelta)))
                    }
                }

                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 0.5)
                    .padding(.leading, 40)

                featureToggleRow(
                    icon: "thermometer.sun.fill",
                    iconColor: GlideTheme.orange,
                    label: "Heat Protection",
                    subtitle: "Pause charging when hot",
                    isOn: $heatProtectionEnabled
                )
                
                if heatProtectionEnabled {
                    HStack {
                        Spacer().frame(width: 40)
                        
                        let sliderVal = draggingHeatThreshold ?? Double(heatProtectionThreshold)
                        let displayVal = temperatureUnit == "F" ? Int(sliderVal * 9/5 + 32) : Int(sliderVal)
                        
                        ThickSlider(
                            value: Binding(
                                get: { sliderVal },
                                set: { draggingHeatThreshold = $0 }
                            ),
                            range: 30...40,
                            step: 1,
                            fillStyle: AnyShapeStyle(GlideTheme.orange),
                            onEditingChanged: { editing in
                                if !editing, let v = draggingHeatThreshold {
                                    heatProtectionThreshold = Int(v)
                                    draggingHeatThreshold = nil
                                }
                            }
                        )
                        .frame(height: 24)
                        
                        Text("\(displayVal)°\(temperatureUnit)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.primary)
                            .monospacedDigit()
                            .frame(width: 45, alignment: .trailing)
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                }
                
                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 0.5)
                    .padding(.leading, 40)

                featureToggleRow(
                    icon: "minus.circle",
                    iconColor: GlideTheme.signalRed,
                    label: "Force Discharge",
                    subtitle: isForceDischarging ? "Running on battery · stops at 20%" : "Run entirely on battery",
                    isOn: $forceDischargeEnabled
                )

                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(height: 0.5)
                    .padding(.leading, 40)

                featureToggleRow(
                    icon: "arrow.triangle.2.circlepath",
                    iconColor: GlideTheme.purple,
                    label: "Calibration Cycle",
                    subtitle: calibrationPhase == 0 ? "Calibrate battery" : ((model.snapshot?.isPluggedIn ?? false) ? "Calibrating" : "Plug in charger"),
                    isOn: Binding(
                        get: { calibrationPhase != 0 },
                        set: { on in
                            withAnimation(.spring(duration: 0.2)) {
                                if on {
                                    calibrationPhase = 1
                                    if forceDischargeEnabled {
                                        forceDischargeEnabled = false
                                        isForceDischarging = false
                                        daemon.setForceDischarge(false)
                                    }
                                } else {
                                    calibrationPhase = 0
                                    isForceDischarging = false
                                    forceDischargeEnabled = false
                                    daemon.setForceDischarge(false)
                                    daemon.setLimit(primaryChargeLimit)
                                }
                            }
                        }
                    )
                )
            }
            .glassCard()
            .disabled(!license.isPro)
            .opacity(license.isPro ? 1.0 : 0.6)

            if let hwErr = daemon.lastHardwareError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(GlideTheme.orange)
                    Text(hwErr)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button {
                        daemon.lastHardwareError = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(GlideTheme.orange.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(GlideTheme.orange.opacity(0.22), lineWidth: 0.5)
                )
                .padding(.top, 8)
            }
        }
    }
    

    private func featureToggleRow(
        icon: String,
        iconColor: Color,
        label: String,
        subtitle: String,
        isOn: Binding<Bool>,
        isProcessing: Bool = false
    ) -> some View {

        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.medium))
                .foregroundStyle(iconColor)
                .frame(width: 28, height: 28)
                .background(iconColor.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.subheadline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, 6)
    }

    private func nextChargeString(for date: Date, level: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        let dateStr = Calendar.current.isDateInToday(date) ? "Today at \(formatter.string(from: date))" : "Tomorrow at \(formatter.string(from: date))"
        return "\(dateStr) to \(level)%"
    }

    private func shortClock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

// MARK: - Helper Views

struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = blendingMode
        v.state = .active
        return v
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

struct ThickSlider: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var fillStyle: AnyShapeStyle
    var onEditingChanged: (Bool) -> Void

    var body: some View {
        GeometryReader { geo in
            let pct = max(0, min(1, (value - range.lowerBound) / (range.upperBound - range.lowerBound)))

            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Rectangle().fill(fillStyle)
                    .mask(
                        ZStack(alignment: .leading) {
                            Capsule().frame(width: max(20, geo.size.width * CGFloat(pct)))
                            Color.clear
                        }
                    )
            }
            .clipShape(Capsule())
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        onEditingChanged(true)
                        let p = max(0, min(1, drag.location.x / geo.size.width))
                        let raw = range.lowerBound + Double(p) * (range.upperBound - range.lowerBound)
                        value = min(range.upperBound, max(range.lowerBound, round(raw / step) * step))
                    }
                    .onEnded { _ in
                        onEditingChanged(false)
                    }
            )
        }
        .frame(height: 28)
    }
}
