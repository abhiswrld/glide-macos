import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers
import GlideCore

private struct GlideSettingsBackup: Codable {
    var schemaVersion: Int = 1
    var exportedAt: Date = Date()
    var appVersion: String = GlideCore.version
    var boolPrefs: [String: Bool]
    var intPrefs: [String: Int]
    var stringPrefs: [String: String]
    var profiles: [String: GlideProfileConfig]
    var shortcuts: [String: GlideKeyCombo]
    var manualSchedule: [Int: [ManualScheduleEntry]]
}

struct SettingsView: View {
    @EnvironmentObject var model: BatteryModel
    @EnvironmentObject var daemon: DaemonModel

    @AppStorage("menuBarIcon") private var menuBarIcon: String = "standard"
    @AppStorage("showPercentInMenuBar") private var showPercentInMenuBar: Bool = true
    @AppStorage("showTempInMenuBar") private var showTempInMenuBar: Bool = false
    @AppStorage("showWattsInMenuBar") private var showWattsInMenuBar: Bool = false
    @AppStorage("showETAInMenuBar") private var showETAInMenuBar: Bool = false
    @AppStorage("menuBarScrollLimitEnabled") private var menuBarScrollLimitEnabled: Bool = true
    @AppStorage("temperatureUnit") private var temperatureUnit: String = "C"
    @AppStorage("systemNotifications") private var systemNotifications: Bool = true
    @AppStorage("lowBatteryAlertEnabled") private var lowBatteryAlertEnabled: Bool = false
    @AppStorage("lowBatteryAlertThreshold") private var lowBatteryAlertThreshold: Int = 20
    @AppStorage("thermalAlertEnabled") private var thermalAlertEnabled: Bool = false
    @AppStorage("thermalAlertThreshold") private var thermalAlertThreshold: Int = 40
    @AppStorage("healthDropAlertEnabled") private var healthDropAlertEnabled: Bool = true
    @AppStorage("launchAtLogin") private var launchAtLogin: Bool = false
    @AppStorage("keepLimitOnQuit") private var keepLimitOnQuit: Bool = false
    @AppStorage("magsafeLEDMode") private var magsafeLEDMode: String = "system"
    
    @StateObject private var licenseManager = LicenseManager.shared
    @ObservedObject private var shortcutManager = ShortcutManager.shared
    @State private var showActivationSheet = false
    @State private var isProBadgeHovered = false
    @State private var copiedDiagnostics = false
    @State private var backupMessage: (text: String, isError: Bool)?
    @State private var expandedProfile: GlideProfile?
    @State private var profileRevision = 0
    @State private var recordingShortcut: GlideShortcutAction?
    @State private var keyMonitor: Any?
    
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                menuBarSection
                shortcutsSection
                alertsSection
                preferencesSection
                profilesSection
                hardwareSection
                backupSection
                aboutSection
                dangerZoneSection
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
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
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: showActivationSheet)
        .onDisappear {
            stopRecordingShortcut()
        }
    }



    // MARK: - Menu Bar

    private var menuBarSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Menu Bar")

            VStack(spacing: 4) {
                // Icon style
                HStack(spacing: 12) {
                    settingsIcon("menubar.rectangle", color: GlideTheme.teal)
                    iconPillPicker(
                        options: [("battery.100", "standard"), ("circle", "circle"), ("battery.100", "vertical")],
                        selection: $menuBarIcon
                    )
                    .disabled(!licenseManager.isPro)
                    .opacity(licenseManager.isPro ? 1.0 : 0.6)
                    
                    if !licenseManager.isPro {
                        Text("PRO")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(GlideTheme.pink)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .background(GlideTheme.pink.opacity(0.15))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
                .padding(.vertical, 6)

                settingsDivider

                // Show percent
                settingsToggleRow(
                    icon: "percent",
                    iconColor: GlideTheme.signalGreen,
                    label: "Show % in Menu Bar",
                    isOn: $showPercentInMenuBar
                )

                settingsDivider

                // Menu Only Mode (Hide Dock Icon)
                settingsToggleRow(
                    icon: "dock.rectangle",
                    iconColor: GlideTheme.purple,
                    label: "Menu Bar Only Mode",
                    isOn: Binding(
                        get: { UserDefaults.standard.bool(forKey: "hideDockIcon") },
                        set: { UserDefaults.standard.set($0, forKey: "hideDockIcon") }
                    )
                )

                settingsDivider

                // Show temp
                settingsToggleRow(
                    icon: "thermometer.medium",
                    iconColor: GlideTheme.orange,
                    label: "Show Temp in Menu Bar",
                    isOn: $showTempInMenuBar
                )

                settingsDivider

                proToggleRow(
                    icon: "bolt.fill",
                    iconColor: GlideTheme.teal,
                    label: "Show Watts in Menu Bar",
                    isOn: $showWattsInMenuBar
                )

                settingsDivider

                proToggleRow(
                    icon: "timer",
                    iconColor: GlideTheme.blue,
                    label: "Show ETA to Limit",
                    isOn: $showETAInMenuBar
                )

                settingsDivider

                proToggleRow(
                    icon: "arrow.up.and.down.circle",
                    iconColor: GlideTheme.signalGreen,
                    label: "Scroll Icon for Limit (±5%)",
                    isOn: $menuBarScrollLimitEnabled
                )
            }
            .glassCard()
        }
    }

    // MARK: - Global Keyboard Shortcuts

    private var shortcutsSection: some View {
        let _ = shortcutManager.revision
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionHeader("Shortcuts")
                Spacer()
                Button("Defaults") {
                    for action in GlideShortcutAction.allCases {
                        if !action.isProOnly || licenseManager.isPro {
                            shortcutManager.setCombo(action.defaultCombo, for: action)
                        }
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(GlideTheme.blue)
                .buttonStyle(.plain)
                .padding(.bottom, 4)

                Text("·")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.bottom, 4)

                Button("Clear") {
                    stopRecordingShortcut()
                    shortcutManager.clearAll()
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
                .padding(.bottom, 4)
            }

            VStack(spacing: 4) {
                ForEach(Array(GlideShortcutAction.allCases.enumerated()), id: \.element.id) { index, action in
                    if index > 0 { settingsDivider }
                    let locked = action.isProOnly && !licenseManager.isPro
                    let isRecording = recordingShortcut == action
                    let combo = shortcutManager.combo(for: action)

                    HStack(spacing: 10) {
                        settingsIcon(action.icon, color: locked ? .secondary : GlideTheme.teal)
                        Text(action.label)
                            .font(.subheadline)
                            .lineLimit(1)
                        if locked {
                            Text("PRO")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(GlideTheme.pink)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(GlideTheme.pink.opacity(0.15))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        Spacer()
                        Button {
                            if isRecording {
                                stopRecordingShortcut()
                            } else {
                                startRecordingShortcut(for: action)
                            }
                        } label: {
                            Text(isRecording ? "Press keys…" : (combo?.displayString ?? "Record"))
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(isRecording ? GlideTheme.signalGreen : (combo != nil ? .primary : .secondary))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(isRecording ? GlideTheme.signalGreen.opacity(0.16) : Color.white.opacity(0.08))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(isRecording ? GlideTheme.signalGreen.opacity(0.45) : Color.white.opacity(0.08), lineWidth: 0.6)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(locked)

                        if combo != nil && !isRecording && !locked {
                            Button {
                                shortcutManager.setCombo(nil, for: action)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 5)
                    .opacity(locked ? 0.6 : 1.0)
                }
            }
            .glassCard()
        }
    }

    private func startRecordingShortcut(for action: GlideShortcutAction) {
        stopRecordingShortcut()
        recordingShortcut = action
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape
                self.stopRecordingShortcut()
                return nil
            }
            if event.keyCode == 51 { // Delete clears
                self.shortcutManager.setCombo(nil, for: action)
                self.stopRecordingShortcut()
                return nil
            }
            let mods = GlideKeyCombo.carbonModifiers(from: event.modifierFlags)
            guard mods != 0 else { return nil } // Require at least one modifier key
            let combo = GlideKeyCombo(keyCode: UInt32(event.keyCode), modifiers: mods)
            self.shortcutManager.setCombo(combo, for: action)
            self.stopRecordingShortcut()
            return nil
        }
    }

    private func stopRecordingShortcut() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        recordingShortcut = nil
    }

    // MARK: - Smart Alerts

    private var alertsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Smart Alerts")

            VStack(spacing: 4) {
                settingsToggleRow(
                    icon: "battery.25",
                    iconColor: GlideTheme.signalRed,
                    label: "Low Battery Alert",
                    isOn: $lowBatteryAlertEnabled
                )

                if lowBatteryAlertEnabled {
                    HStack {
                        Spacer().frame(width: 40)
                        Text("Notify below")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Stepper(
                            value: $lowBatteryAlertThreshold,
                            in: 10...35,
                            step: 5
                        ) {
                            Text("\(lowBatteryAlertThreshold)%")
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                        }
                        .controlSize(.small)
                    }
                    .padding(.bottom, 6)
                }

                settingsDivider

                settingsToggleRow(
                    icon: "flame.fill",
                    iconColor: GlideTheme.orange,
                    label: "Thermal Alert (Unplugged)",
                    isOn: $thermalAlertEnabled
                )

                if thermalAlertEnabled {
                    let tempLabel = temperatureUnit == "F"
                        ? "\(Int(Double(thermalAlertThreshold) * 9.0 / 5.0 + 32.0))°F"
                        : "\(thermalAlertThreshold)°C"
                    HStack {
                        Spacer().frame(width: 40)
                        Text("Notify above")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Stepper(
                            value: $thermalAlertThreshold,
                            in: 35...45,
                            step: 1
                        ) {
                            Text(tempLabel)
                                .font(.caption.weight(.bold))
                                .monospacedDigit()
                        }
                        .controlSize(.small)
                    }
                    .padding(.bottom, 6)
                }

                settingsDivider

                settingsToggleRow(
                    icon: "heart.text.square.fill",
                    iconColor: GlideTheme.pink,
                    label: "Health Drop Alert",
                    isOn: $healthDropAlertEnabled
                )
            }
            .glassCard()
        }
    }

    // MARK: - Preferences

    private var preferencesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Preferences")

            VStack(spacing: 4) {
                // Temperature unit
                HStack(spacing: 12) {
                    settingsIcon("ruler", color: GlideTheme.blue)
                    Text("Temperature Unit")
                        .font(.subheadline)
                    Spacer()
                    textPillPicker(
                        options: [("°F", "F"), ("°C", "C")],
                        selection: $temperatureUnit
                    )
                }
                .padding(.vertical, 6)

                settingsDivider
                
                // System notifications
                settingsToggleRow(
                    icon: "bell.badge.fill",
                    iconColor: GlideTheme.signalGreen,
                    label: "System Notifications",
                    isOn: $systemNotifications
                )
                
                settingsDivider
                // Launch at Login
                settingsToggleRow(
                    icon: "macwindow",
                    iconColor: GlideTheme.purple,
                    label: "Launch at Login",
                    isOn: Binding(
                        get: { launchAtLogin },
                        set: { on in
                            launchAtLogin = on
                            if #available(macOS 13.0, *) {
                                do {
                                    if on {
                                        try SMAppService.mainApp.register()
                                    } else {
                                        try SMAppService.mainApp.unregister()
                                    }
                                } catch {
                                    print("Launch at login error: \(error)")
                                }
                            }
                        }
                    )
                )
                
                settingsDivider

                settingsToggleRow(
                    icon: "lock.fill",
                    iconColor: GlideTheme.teal,
                    label: "Keep Limit on Quit",
                    isOn: $keepLimitOnQuit
                )

                settingsDivider
                
                // MagSafe LED mode picker
                HStack(spacing: 10) {
                    settingsIcon("lightbulb.fill", color: GlideTheme.orange)
                    Text("MagSafe")
                        .font(.subheadline)
                        .lineLimit(1)
                    if !licenseManager.isPro {
                        proBadge
                    }
                    Spacer()
                    textPillPicker(
                        options: [("Auto", "system"), ("Hold", "holdGreen"), ("Off", "off")],
                        selection: $magsafeLEDMode
                    )
                    .disabled(!licenseManager.isPro)
                    .onChange(of: magsafeLEDMode) { _, newValue in
                        guard licenseManager.isPro else { return }
                        if newValue == "system" {
                            daemon.setMagSafeLED(0)
                        } else if newValue == "off" {
                            daemon.setMagSafeLED(3)
                        }
                    }
                }
                .padding(.vertical, 6)
                .opacity(licenseManager.isPro ? 1.0 : 0.6)
            }
            .glassCard()
        }
    }

    // MARK: - Custom Profiles (Pro)

    private var profilesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                sectionHeader("Profiles")
                if !licenseManager.isPro {
                    Text("PRO")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(GlideTheme.pink)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(GlideTheme.pink.opacity(0.15))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .padding(.bottom, 4)
                }
            }

            VStack(spacing: 4) {
                ForEach(Array(GlideProfile.allCases.enumerated()), id: \.element.id) { index, profile in
                    if index > 0 { settingsDivider }
                    profileEditorRow(profile)
                }
            }
            .glassCard()
            .disabled(!licenseManager.isPro)
            .opacity(licenseManager.isPro ? 1.0 : 0.6)
        }
    }

    private func profileEditorRow(_ profile: GlideProfile) -> some View {
        let _ = profileRevision
        let isExpanded = expandedProfile == profile
        let cfg = profile.config
        let summary = cfg.topUp ? "Top-Up 100%" : "\(cfg.limit)%"

        return VStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    expandedProfile = isExpanded ? nil : profile
                }
            } label: {
                HStack(spacing: 12) {
                    settingsIcon(profile.icon, color: profileColor(profile))
                    Text(profile.label)
                        .font(.subheadline)
                        .lineLimit(1)
                    Spacer()
                    Text(summary)
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Text("Name")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        TextField(
                            profile.defaultLabel,
                            text: Binding(
                                get: { profile.config.name.isEmpty ? profile.defaultLabel : profile.config.name },
                                set: { newName in
                                    var next = profile.config
                                    next.name = String(newName.prefix(14))
                                    profile.saveConfig(next)
                                    profileRevision += 1
                                }
                            )
                        )
                        .textFieldStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .multilineTextAlignment(.trailing)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .frame(maxWidth: 120)
                        .background(Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }

                    HStack {
                        Text("Top-Up 100%")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { profile.config.topUp },
                            set: { on in
                                var next = profile.config
                                next.topUp = on
                                if on { next.limit = 100 }
                                profile.saveConfig(next)
                                profileRevision += 1
                            }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .labelsHidden()
                    }

                    if !profile.config.topUp {
                        HStack {
                            Text("Limit")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Stepper(
                                value: Binding(
                                    get: { profile.config.limit },
                                    set: { val in
                                        var next = profile.config
                                        next.limit = val
                                        profile.saveConfig(next)
                                        profileRevision += 1
                                    }
                                ),
                                in: 60...100,
                                step: 5
                            ) {
                                Text("\(profile.config.limit)%")
                                    .font(.caption.weight(.bold))
                                    .monospacedDigit()
                            }
                        }

                        HStack {
                            Text("Sailing Mode")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { profile.config.sailing },
                                set: { on in
                                    var next = profile.config
                                    next.sailing = on
                                    profile.saveConfig(next)
                                    profileRevision += 1
                                }
                            ))
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .labelsHidden()
                        }
                    }

                    HStack {
                        Text("Heat Guard")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { profile.config.heatProtection },
                            set: { on in
                                var next = profile.config
                                next.heatProtection = on
                                profile.saveConfig(next)
                                profileRevision += 1
                            }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .labelsHidden()
                    }

                    HStack {
                        Spacer()
                        Button("Reset Default") {
                            profile.resetConfig()
                            profileRevision += 1
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .buttonStyle(.plain)
                    }
                }
                .padding(.leading, 40)
                .padding(.bottom, 6)
            }
        }
    }

    private func profileColor(_ profile: GlideProfile) -> Color {
        switch profile {
        case .desk: return GlideTheme.blue
        case .travel: return GlideTheme.teal
        case .preserve: return GlideTheme.signalGreen
        case .custom1: return GlideTheme.purple
        case .custom2: return GlideTheme.orange
        }
    }

    // MARK: - Hardware Diagnostics

    private var hardwareSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Hardware")

            VStack(spacing: 4) {
                HStack(spacing: 12) {
                    settingsIcon("cpu.fill", color: GlideTheme.teal)
                    Text("Engine")
                        .font(.subheadline)
                        .lineLimit(1)
                    Spacer()
                    Text(friendlyBackendName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.vertical, 6)

                settingsDivider

                HStack(spacing: 12) {
                    settingsIcon("bolt.horizontal.fill", color: daemon.isConnected ? GlideTheme.signalGreen : GlideTheme.signalRed)
                    Text("Helper")
                        .font(.subheadline)
                        .lineLimit(1)
                    Spacer()
                    Text(daemon.isConnected ? "Connected" : "Offline")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(daemon.isConnected ? GlideTheme.signalGreen : GlideTheme.signalRed)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .padding(.vertical, 6)

                if let mv = model.snapshot?.raw["Voltage"] {
                    settingsDivider
                    HStack(spacing: 12) {
                        settingsIcon("bolt.fill", color: GlideTheme.blue)
                        Text("Voltage")
                            .font(.subheadline)
                            .lineLimit(1)
                        Spacer()
                        Text(String(format: "%.2f V", Double(mv) / 1000.0))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.vertical, 6)
                }

                if let ma = model.snapshot?.raw["Amperage"] {
                    settingsDivider
                    HStack(spacing: 12) {
                        settingsIcon("waveform.path.ecg", color: GlideTheme.orange)
                        Text("Current")
                            .font(.subheadline)
                            .lineLimit(1)
                        Spacer()
                        Text("\(ma) mA")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.vertical, 6)
                }

                settingsDivider

                Button {
                    copyDiagnostics()
                } label: {
                    HStack(spacing: 12) {
                        settingsIcon(copiedDiagnostics ? "checkmark" : "doc.on.doc", color: copiedDiagnostics ? GlideTheme.signalGreen : GlideTheme.blue)
                        Text(copiedDiagnostics ? "Copied Diagnostics" : "Copy Diagnostics")
                            .font(.subheadline)
                            .foregroundStyle(copiedDiagnostics ? GlideTheme.signalGreen : .primary)
                        Spacer()
                    }
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
            .glassCard()
        }
    }

    private func copyDiagnostics() {
        var size: Int = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var modelBuf = [CChar](repeating: 0, count: max(1, size))
        sysctlbyname("hw.model", &modelBuf, &size, nil, 0)
        let hwModel = String(cString: modelBuf)

        let s = model.snapshot
        let limit = UserDefaults.standard.integer(forKey: "primaryChargeLimit")
        let lines = [
            "Glide Diagnostics",
            "Version: \(GlideCore.version)",
            "macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Hardware: \(hwModel)",
            "Engine: \(daemon.backendName ?? "unknown")",
            "Helper Connected: \(daemon.isConnected)",
            "Battery: \(s.map { "\($0.percent)%" } ?? "—") (pluggedIn=\(s?.isPluggedIn ?? false), charging=\(s?.isCharging ?? false))",
            "Primary Limit: \(limit == 0 ? 80 : limit)%",
            "Cycle Count: \(s.map { "\($0.cycleCount)" } ?? "—")",
            "Health: \(s?.healthPercent.map { "\($0)%" } ?? "—")",
            "Temperature: \(s?.temperatureC.map { String(format: "%.1f°C", $0) } ?? "—")",
            "Adapter / System / Battery: \(s?.adapterWatts.map { String(format: "%.1fW", $0) } ?? "—") / \(s?.systemWatts.map { String(format: "%.1fW", $0) } ?? "—") / \(s?.watts.map { String(format: "%.1fW", $0) } ?? "—")",
        ]
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        copiedDiagnostics = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            copiedDiagnostics = false
        }
    }

    private var friendlyBackendName: String {
        switch daemon.backendName {
        case "nativePowerUI": return "PowerUI"
        case "smcFirmware": return "SMC (bfF0)"
        case "smcLegacyCHTE": return "SMC (CHTE)"
        case "smcLegacyCH0B": return "SMC (CH0B)"
        case "smcLegacyBCLM": return "SMC (BCLM)"
        case "smcAdapter": return "Adapter"
        case "unsupported": return "Unsupported"
        case "legacy": return "Legacy"
        case nil: return "Checking…"
        default: return daemon.backendName ?? "Unknown"
        }
    }
    
    // MARK: - Backup & Restore

    private var backupSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Backup")

            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        exportSettingsBackup()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.caption.weight(.semibold))
                            Text("Export Settings")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.07))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        importSettingsBackup()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.down")
                                .font(.caption.weight(.semibold))
                            Text("Import Settings")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.07))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if let msg = backupMessage {
                    Text(msg.text)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(msg.isError ? GlideTheme.signalRed : GlideTheme.signalGreen)
                        .frame(maxWidth: .infinity, alignment: .center)
                } else {
                    Text("Saves preferences, 5 profiles, shortcuts, and schedules as JSON.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
            }
            .glassCard()
        }
    }

    private static let backupBoolKeys = [
        "sailingEnabled", "heatProtectionEnabled", "smartChargingEnabled",
        "showPercentInMenuBar", "showTempInMenuBar", "showWattsInMenuBar",
        "showETAInMenuBar", "menuBarScrollLimitEnabled", "hideDockIcon",
        "systemNotifications", "lowBatteryAlertEnabled", "thermalAlertEnabled",
        "healthDropAlertEnabled", "keepLimitOnQuit",
    ]
    private static let backupIntKeys = [
        "primaryChargeLimit", "sailingDelta", "sailingLowerLimit",
        "heatProtectionThreshold", "smartPrechargeLeadMinutes",
        "lowBatteryAlertThreshold", "thermalAlertThreshold",
    ]
    private static let backupStringKeys = [
        "menuBarIcon", "temperatureUnit", "magsafeLEDMode",
    ]

    private func exportSettingsBackup() {
        let defaults = UserDefaults.standard
        var bools: [String: Bool] = [:]
        for k in Self.backupBoolKeys { bools[k] = defaults.bool(forKey: k) }
        var ints: [String: Int] = [:]
        for k in Self.backupIntKeys { ints[k] = defaults.integer(forKey: k) }
        var strings: [String: String] = [:]
        for k in Self.backupStringKeys {
            if let v = defaults.string(forKey: k) { strings[k] = v }
        }
        var profiles: [String: GlideProfileConfig] = [:]
        for p in GlideProfile.allCases { profiles[p.rawValue] = p.config }
        var shortcuts: [String: GlideKeyCombo] = [:]
        for a in GlideShortcutAction.allCases {
            if let c = shortcutManager.combo(for: a) { shortcuts[a.rawValue] = c }
        }

        let payload = GlideSettingsBackup(
            boolPrefs: bools,
            intPrefs: ints,
            stringPrefs: strings,
            profiles: profiles,
            shortcuts: shortcuts,
            manualSchedule: SmartChargingModel.shared.manualSchedule
        )

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Glide-Settings-Backup.json"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            do {
                let data = try encoder.encode(payload)
                try data.write(to: url, options: .atomic)
                showBackupStatus("Exported settings backup.", isError: false)
            } catch {
                showBackupStatus("Export failed: \(error.localizedDescription)", isError: true)
            }
        }
    }

    private func importSettingsBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let data = try Data(contentsOf: url)
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                let payload = try decoder.decode(GlideSettingsBackup.self, from: data)

                let defaults = UserDefaults.standard
                for (k, v) in payload.boolPrefs where Self.backupBoolKeys.contains(k) {
                    defaults.set(v, forKey: k)
                }
                for (k, v) in payload.intPrefs where Self.backupIntKeys.contains(k) {
                    defaults.set(v, forKey: k)
                }
                for (k, v) in payload.stringPrefs where Self.backupStringKeys.contains(k) {
                    defaults.set(v, forKey: k)
                }
                for (raw, cfg) in payload.profiles {
                    if let p = GlideProfile(rawValue: raw) {
                        p.saveConfig(cfg)
                    }
                }
                for action in GlideShortcutAction.allCases {
                    shortcutManager.setCombo(payload.shortcuts[action.rawValue], for: action)
                }
                SmartChargingModel.shared.manualSchedule = payload.manualSchedule
                SmartChargingModel.shared.saveManualSchedule()

                if let restoredLimit = payload.intPrefs["primaryChargeLimit"], (60...100).contains(restoredLimit) {
                    daemon.setLimit(restoredLimit, persist: true)
                }
                profileRevision += 1
                showBackupStatus("Restored settings, profiles & schedule.", isError: false)
            } catch {
                showBackupStatus("Invalid backup file.", isError: true)
            }
        }
    }

    private func showBackupStatus(_ text: String, isError: Bool) {
        backupMessage = (text, isError)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
            backupMessage = nil
        }
    }

    // MARK: - About
    
    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("About Glide")

            VStack(spacing: 4) {
                HStack(spacing: 12) {
                    settingsIcon("info.circle", color: GlideTheme.blue)
                    Text("Version")
                        .font(.body)
                    Spacer()
                    Text(GlideCore.version)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 14)
                }
                .padding(.vertical, 6)

                settingsDivider

                HStack(spacing: 12) {
                    settingsIcon("star.fill", color: licenseColor)
                    Text("License Status")
                        .font(.body)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer()
                    
                    if case .unverified = licenseManager.status {
                        Button("Activate Pro") {
                            showActivationSheet = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(GlideTheme.pink)
                        // .controlSize(.small) removed
                    } else if case .error = licenseManager.status {
                        Button("Activate Pro") {
                            showActivationSheet = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(GlideTheme.pink)
                        // .controlSize(.small) removed
                    } else {
                        Group {
                            if isProBadgeHovered {
                                if case .trial = licenseManager.status {
                                    Button("Enter Key") {
                                        showActivationSheet = true
                                    }
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .background(GlideTheme.pink.opacity(0.15))
                                    .foregroundStyle(GlideTheme.pink)
                                    .clipShape(Capsule())
                                    .buttonStyle(.plain)
                                } else {
                                    Button("Deactivate") {
                                        Task {
                                            await licenseManager.deactivateLicense()
                                        }
                                    }
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .background(Color.red.opacity(0.15))
                                    .foregroundStyle(.red)
                                    .clipShape(Capsule())
                                    .buttonStyle(.plain)
                                }
                            } else {
                                Text(licenseText)
                                    .font(.subheadline.weight(.heavy))
                                    .foregroundStyle(licenseColor)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule()
                                            .fill(licenseColor.opacity(0.15))
                                            .shadow(color: licenseColor.opacity(0.4), radius: 6, x: 0, y: 0)
                                    )
                            }
                        }
                        .onHover { hovering in
                            withAnimation(.easeInOut(duration: 0.15)) {
                                isProBadgeHovered = hovering
                            }
                            if hovering {
                                NSCursor.pointingHand.push()
                            } else {
                                NSCursor.pop()
                            }
                        }
                    }
                }
                .padding(.vertical, 6)
                
            }
            .glassCard()
            
            Button(action: {
                SparkleManager.shared.checkForUpdates()
            }) {
                Text("Check for Updates")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(GlideTheme.blue)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(GlideTheme.blue.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(GlideTheme.blue.opacity(0.22), lineWidth: 0.5)
                    )
            }
            .buttonStyle(.plain)
        }
    }
    
    // MARK: - Danger Zone
    
    private var dangerZoneSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader("Developer & Danger Zone")

            VStack(spacing: 4) {
                Button(action: {
                    NotificationCenter.default.post(name: NSNotification.Name("TriggerOnboarding"), object: nil)
                }) {
                    HStack(spacing: 12) {
                        settingsIcon("sparkles.rectangle.stack.fill", color: GlideTheme.blue)
                        Text("Restart Onboarding")
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)

                settingsDivider

                Button(action: {
                    uninstallGlide()
                }) {
                    HStack(spacing: 12) {
                        settingsIcon("trash.fill", color: GlideTheme.signalRed)
                        Text("Complete Uninstall")
                            .font(.subheadline)
                            .foregroundStyle(GlideTheme.signalRed)
                        Spacer()
                    }
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
            .glassCard()
        }
    }
    
    private func uninstallGlide() {
        let alert = NSAlert()
        alert.messageText = "Uninstall Glide?"
        alert.informativeText = "This will reset your charge limit to 100%, remove the background helper, preferences, and history, and move Glide to the Trash. You will be prompted for your password."
        alert.addButton(withTitle: "Uninstall")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .critical

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        // Save current state in case the user cancels the password prompt
        let previousLimitRaw = UserDefaults.standard.integer(forKey: "primaryChargeLimit")
        let previousLimit = previousLimitRaw == 0 ? 80 : previousLimitRaw
        let previousFD = UserDefaults.standard.bool(forKey: "forceDischargeEnabled")

        let shellScript = """
        (/Library/PrivilegedHelperTools/glide-daemon set 100 >/dev/null 2>&1 || true)
        (launchctl bootout system/com.abhinav.glide-daemon >/dev/null 2>&1 || launchctl unload -w /Library/LaunchDaemons/com.abhinav.glide-daemon.plist >/dev/null 2>&1 || true)
        rm -f /Library/LaunchDaemons/com.abhinav.glide-daemon.plist /Library/PrivilegedHelperTools/glide-daemon /var/root/Library/Preferences/com.abhinav.glide-daemon.plist
        """
        let escapedForAppleScript = shellScript
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "; ")
        let appleScriptSource = "do shell script \"\(escapedForAppleScript)\" with administrator privileges"

        let home = NSHomeDirectory()
        let appURL = Bundle.main.bundleURL

        // Reset active adapter/LED states before booting out the helper
        daemon.setForceDischarge(false)
        daemon.setMagSafeLED(0)

        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            let script = NSAppleScript(source: appleScriptSource)
            script?.executeAndReturnError(&error)

            DispatchQueue.main.async {
                if let error {
                    // Restore prior hardware state if user cancelled or auth failed
                    if previousFD {
                        self.daemon.setForceDischarge(true)
                    } else {
                        self.daemon.setLimit(previousLimit, persist: false)
                    }
                    let code = error[NSAppleScript.errorNumber] as? Int ?? 0
                    if code == -128 { return } // User clicked Cancel in password prompt
                    let errAlert = NSAlert()
                    errAlert.messageText = "Uninstall failed"
                    errAlert.informativeText = (error[NSAppleScript.errorMessage] as? String)
                        ?? "Could not remove the background helper. Please check your password and try again."
                    errAlert.alertStyle = .warning
                    errAlert.runModal()
                    return
                }

                // Mark uninstalling so applicationWillTerminate skips daemon XPC & pref writes
                AppDelegate.shared?.isUninstalling = true
                if #available(macOS 13.0, *) {
                    try? SMAppService.mainApp.unregister()
                }

                // Clean up user-owned data & preferences using real home directory (not root's ~)
                let fm = FileManager.default
                let userPaths = [
                    "\(home)/Library/Application Support/Glide",
                    "\(home)/Library/Caches/com.abhiswrld.Glide",
                    "\(home)/Library/Caches/com.abhinav.Glide",
                    "\(home)/Library/Preferences/com.abhiswrld.Glide.plist",
                    "\(home)/Library/Preferences/com.abhinav.Glide.plist",
                ]
                for path in userPaths where fm.fileExists(atPath: path) {
                    try? fm.removeItem(atPath: path)
                }
                for domain in ["com.abhiswrld.Glide", "com.abhinav.Glide"] {
                    UserDefaults.standard.removePersistentDomain(forName: domain)
                }
                if let bundleID = Bundle.main.bundleIdentifier {
                    UserDefaults.standard.removePersistentDomain(forName: bundleID)
                }
                UserDefaults.standard.synchronize()

                // Move app bundle to Trash (only matches alert text and respects Finder/macOS)
                var trashError: String?
                do {
                    try fm.trashItem(at: appURL, resultingItemURL: nil)
                } catch {
                    trashError = error.localizedDescription
                }

                if let trashError {
                    let doneAlert = NSAlert()
                    doneAlert.messageText = "Helper Removed"
                    doneAlert.informativeText = "The background helper and data were removed, but Glide couldn’t be moved to the Trash automatically (\(trashError)). You can drag it to the Trash manually."
                    doneAlert.runModal()
                }

                NSApp.terminate(nil)
            }
        }
    }
    
    private var licenseText: String {
        switch licenseManager.status {
        case .earlyAdopter: return "Early Adopter"
        case .licensed: return "Pro"
        case .trial(let days): return "Trial · \(days)d"
        case .unverified: return "Free"
        case .error(let msg): return "Error: \(msg)"
        }
    }
    
    private var licenseColor: Color {
        switch licenseManager.status {
        case .earlyAdopter, .licensed: return GlideTheme.pink
        case .trial: return GlideTheme.signalGreen
        case .error: return .red
        case .unverified: return .secondary
        }
    }

    // MARK: - Shared Components

    private func iconPillPicker(options: [(String, String)], selection: Binding<String>) -> some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.1) { label, value in
                Button {
                    selection.wrappedValue = value
                } label: {
                    Image(systemName: label)
                        .font(.body.weight(.semibold))
                        .rotationEffect(.degrees(value == "vertical" ? -90 : 0))
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(selection.wrappedValue == value ? Color.white.opacity(0.15) : Color.clear)
                        )
                        .foregroundStyle(selection.wrappedValue == value ? .primary : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .background(Capsule().fill(Color.white.opacity(0.04)))
    }

    private func textPillPicker(options: [(String, String)], selection: Binding<String>) -> some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.1) { label, value in
                Button {
                    selection.wrappedValue = value
                } label: {
                    Text(label)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(selection.wrappedValue == value ? Color.white.opacity(0.15) : Color.clear)
                        )
                        .foregroundStyle(selection.wrappedValue == value ? .primary : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .background(Capsule().fill(Color.white.opacity(0.04)))
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.bold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.leading, 4)
            .padding(.bottom, 4)
    }

    private func settingsIcon(_ name: String, color: Color) -> some View {
        Image(systemName: name)
            .font(.body.weight(.medium))
            .foregroundStyle(color)
            .frame(width: 28, height: 28)
            .background(color.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var proBadge: some View {
        Text("PRO")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(GlideTheme.pink)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(GlideTheme.pink.opacity(0.15))
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func proToggleRow(icon: String, iconColor: Color, label: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            settingsIcon(icon, color: iconColor)
            Text(label)
                .font(.subheadline)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
            if !licenseManager.isPro {
                proBadge
            }
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .disabled(!licenseManager.isPro)
        }
        .padding(.vertical, 6)
        .opacity(licenseManager.isPro ? 1.0 : 0.6)
    }

    private func settingsToggleRow(icon: String, iconColor: Color, label: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            settingsIcon(icon, color: iconColor)
            Text(label)
                .font(.subheadline)
            Spacer()
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, 6)
    }



    private var settingsDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.06))
            .frame(height: 0.5)
            .padding(.leading, 40)
    }
}
