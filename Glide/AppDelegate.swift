//
//  AppDelegate.swift
//  Glide
//
//  Created by Abhinav on 9/14/26.
//

import Cocoa
import SwiftUI
import GlideCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    nonisolated(unsafe) static var shared: AppDelegate?
    var isUninstalling = false
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private let model = BatteryModel()
    private let daemon = DaemonModel()
    
    private var onboardingWindow: NSWindow?
    private var dashboardWindow: NSWindow?
    private var eventMonitor: Any?
    private var scrollMonitor: Any?
    private var scrollAccumulator: CGFloat = 0
    private var scrollFlashTimer: Timer?
    private var scrollFlashText: String?

    // Read user preferences
    @AppStorage("menuBarIcon") private var menuBarIcon: String = "standard"
    @AppStorage("showTempInMenuBar") private var showTempInMenuBar: Bool = false
    @AppStorage("showPercentInMenuBar") private var showPercentInMenuBar: Bool = true
    @AppStorage("showWattsInMenuBar") private var showWattsInMenuBar: Bool = false
    @AppStorage("showETAInMenuBar") private var showETAInMenuBar: Bool = false
    @AppStorage("menuBarScrollLimitEnabled") private var menuBarScrollLimitEnabled: Bool = true
    @AppStorage("temperatureUnit") private var temperatureUnit: String = "C"
    @AppStorage("hideDockIcon") private var hideDockIcon: Bool = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NotificationCenter.default.addObserver(self, selector: #selector(handleTriggerOnboarding), name: NSNotification.Name("TriggerOnboarding"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(showDashboardWindow), name: NSNotification.Name("OpenDashboard"), object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(showPopover), name: NSNotification.Name("OpenPopover"), object: nil)
        
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(handleStatusItemClick(_:))
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
        DaemonModel.shared = daemon

        NSApp.appearance = NSAppearance(named: .darkAqua)
        
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 320, height: 520)
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        popover.contentViewController = NSHostingController(
            rootView: PopoverView().environmentObject(model).environmentObject(daemon)
        )

        model.onUpdate = { [weak self] snapshot in
            self?.updateStatusItem(snapshot)
        }
        model.start()

        // Observe settings changes to update menu bar immediately
        UserDefaults.standard.register(defaults: [
            "showPercentInMenuBar": true,
            "menuBarScrollLimitEnabled": true,
            "lowBatteryAlertThreshold": 20,
            "thermalAlertThreshold": 40,
            "healthDropAlertEnabled": true,
            "smartPrechargeLeadMinutes": 90,
            "sailingDelta": 5
        ])
        UserDefaults.standard.addObserver(self, forKeyPath: "menuBarIcon", context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: "showTempInMenuBar", context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: "showPercentInMenuBar", context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: "showWattsInMenuBar", context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: "showETAInMenuBar", context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: "temperatureUnit", context: nil)
        UserDefaults.standard.addObserver(self, forKeyPath: "hideDockIcon", context: nil)

        installScrollMonitor()
        setupShortcuts()
        
        updateActivationPolicy()
        
        _ = SparkleManager.shared // Initialize Sparkle updater
        
        // Listen for repair requests from PopoverView
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRepairNotification),
            name: .glideRepairHelper,
            object: nil
        )
        
        checkDaemonSetup()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
            self.scrollMonitor = nil
        }
        ShortcutManager.shared.stop()
        if isUninstalling {
            NSLog("[Glide] applicationWillTerminate: uninstalling, skipping daemon call")
            return
        }
        if UserDefaults.standard.bool(forKey: "keepLimitOnQuit") {
            NSLog("[Glide] applicationWillTerminate: keeping charge limit active")
            return
        }
        NSLog("[Glide] applicationWillTerminate: restoring charge limit to 100%")
        let group = DispatchGroup()
        group.enter()
        
        let connection = NSXPCConnection(machServiceName: GlideXPC.serviceName, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: GlideDaemonProtocol.self)
        connection.resume()
        
        let proxy = connection.remoteObjectProxyWithErrorHandler { _ in
            group.leave()
        } as? GlideDaemonProtocol
        
        proxy?.setLimit(100) { _ in
            group.leave()
        }
        
        _ = group.wait(timeout: .now() + 1.0)
        connection.invalidate()
    }
    
    private func checkDaemonSetup() {
        let daemonPath = "/Library/PrivilegedHelperTools/glide-daemon"
        let installedPlistPath = "/Library/LaunchDaemons/com.abhinav.glide-daemon.plist"
        let isInstalled = FileManager.default.fileExists(atPath: daemonPath)

        NSLog("[Glide] Daemon installed at \(daemonPath): \(isInstalled)")

        guard isInstalled else {
            NSLog("[Glide] Daemon not found, showing onboarding")
            self.showOnboardingWindow()
            return
        }

        let bundlePath = Bundle.main.bundlePath
        let bundledDaemonPath = "\(bundlePath)/Contents/MacOS/glide-daemon"
        let bundledPlistPath = "\(bundlePath)/Contents/Library/LaunchDaemons/com.abhinav.glide-daemon.plist"

        let daemonOutdated = FileManager.default.fileExists(atPath: bundledDaemonPath) &&
            !FileManager.default.contentsEqual(atPath: daemonPath, andPath: bundledDaemonPath)
        let plistMissing = FileManager.default.fileExists(atPath: bundledPlistPath) &&
            !FileManager.default.fileExists(atPath: installedPlistPath)

        if daemonOutdated || plistMissing {
            NSLog("[Glide] Installed daemon differs from app bundle, updating privileged helper...")
            updateInstalledDaemon(daemonSource: bundledDaemonPath, plistSource: bundledPlistPath)
        } else {
            daemon.connect()
        }
    }

    private func updateInstalledDaemon(daemonSource: String, plistSource: String) {
        let script = """
        do shell script "launchctl bootout system/com.abhinav.glide-daemon 2>/dev/null || launchctl unload -w /Library/LaunchDaemons/com.abhinav.glide-daemon.plist 2>/dev/null || true; rm -f /Library/PrivilegedHelperTools/glide-daemon 2>/dev/null || true; mkdir -p /Library/PrivilegedHelperTools && cp -f '\(daemonSource)' /Library/PrivilegedHelperTools/glide-daemon && chown root:wheel /Library/PrivilegedHelperTools/glide-daemon && chmod 755 /Library/PrivilegedHelperTools/glide-daemon && cp -f '\(plistSource)' /Library/LaunchDaemons/com.abhinav.glide-daemon.plist && chown root:wheel /Library/LaunchDaemons/com.abhinav.glide-daemon.plist && chmod 644 /Library/LaunchDaemons/com.abhinav.glide-daemon.plist && (launchctl bootstrap system /Library/LaunchDaemons/com.abhinav.glide-daemon.plist 2>/dev/null || launchctl load -w /Library/LaunchDaemons/com.abhinav.glide-daemon.plist) && launchctl kickstart -k system/com.abhinav.glide-daemon" with administrator privileges
        """

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var error: NSDictionary?
            if let appleScript = NSAppleScript(source: script) {
                appleScript.executeAndReturnError(&error)
                if let error {
                    NSLog("[Glide] Failed to auto-update daemon: \(error)")
                } else {
                    NSLog("[Glide] Successfully auto-updated privileged helper")
                }
            }
            DispatchQueue.main.async {
                self?.daemon.connect()
            }
        }
    }
    
    @objc private func handleRepairNotification() {
        NSLog("[Glide] Received repair notification")
        repairHelper()
    }
    
    @objc private func repairHelper() {
        NSLog("[Glide] repairHelper() called via NotificationCenter")
        
        // Remove the daemon using osascript
        let script = """
        do shell script "(launchctl bootout system/com.abhinav.glide-daemon 2>/dev/null || launchctl unload -w /Library/LaunchDaemons/com.abhinav.glide-daemon.plist 2>/dev/null || true) && rm -f /Library/LaunchDaemons/com.abhinav.glide-daemon.plist && rm -f /Library/PrivilegedHelperTools/glide-daemon" with administrator privileges
        """
        
        var error: NSDictionary?
        if let appleScript = NSAppleScript(source: script) {
            appleScript.executeAndReturnError(&error)
            if let err = error {
                NSLog("[Glide] Error removing daemon: \(err)")
            } else {
                NSLog("[Glide] Successfully removed daemon files and unloaded launchd job")
            }
        }
        
        // Close the popover first so it doesn't steal focus from the onboarding window
        if popover.isShown {
            NSLog("[Glide] Closing popover")
            popover.performClose(nil)
        }
        
        // Force-clear any stale onboarding window reference
        NSLog("[Glide] Clearing stale onboarding window (was nil: %d)", onboardingWindow == nil ? 1 : 0)
        onboardingWindow?.close()
        onboardingWindow = nil
        
        // Small delay so the popover fully dismisses before showing the window
        NSLog("[Glide] Scheduling showOnboardingWindow in 0.3s")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            NSLog("[Glide] Async fired, self is nil: %d", self == nil ? 1 : 0)
            self?.showOnboardingWindow()
        }
    }
    
    @objc private func handleTriggerOnboarding() {
        if popover.isShown {
            popover.performClose(nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.showOnboardingWindow()
        }
    }
    
    @objc func showDashboardWindow() {
        // If window exists and is still visible, just bring it forward
        if let existing = dashboardWindow, existing.isVisible {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        
        // Otherwise create a new window
        let view = ScheduleDashboardView()
            .environmentObject(model)
            .environmentObject(daemon)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 450),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Smart Charging Dashboard"
        window.center()
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden

        self.dashboardWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    func showOnboardingWindow() {
        NSLog("[Glide] showOnboardingWindow() called")
        
        // Close the popover first so it doesn't steal focus from the onboarding window
        if popover.isShown {
            NSLog("[Glide] Closing popover")
            popover.performClose(nil)
        }
        
        // If window exists and is still visible, just bring it forward
        if let existing = onboardingWindow, existing.isVisible {
            NSLog("[Glide] Existing window is visible, bringing to front")
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        
        // Clear any stale reference (e.g. user closed with X button)
        onboardingWindow?.close()
        onboardingWindow = nil
        
        let view = OnboardingView { [weak self] in
            self?.onboardingWindow?.close()
            self?.onboardingWindow = nil
            self?.daemon.connect()
        }
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 530),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.backgroundColor = .clear
        window.isOpaque = false
        window.center()
        window.contentView = NSHostingView(rootView: view)
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace]
        window.delegate = self
        
        self.onboardingWindow = window
        bringOnboardingToFront()
    }

    func bringOnboardingToFront() {
        guard let window = onboardingWindow else { return }
        window.level = .floating
        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
    }
    
    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window == onboardingWindow {
            NSLog("[Glide] Onboarding window closing, connecting to daemon...")
            self.daemon.connect()
            self.onboardingWindow = nil
        }
    }

    override nonisolated func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        Task { @MainActor in
            if keyPath == "hideDockIcon" {
                self.updateActivationPolicy()
            }
            if let s = self.model.snapshot {
                self.updateStatusItem(s)
            }
        }
    }
    
    private func updateActivationPolicy() {
        let hide = UserDefaults.standard.bool(forKey: "hideDockIcon")
        NSApp.setActivationPolicy(hide ? .accessory : .regular)
        if !hide {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func updateStatusItem(_ s: BatterySnapshot) {
        guard let button = statusItem?.button else { return }

        let iconStyle = UserDefaults.standard.string(forKey: "menuBarIcon") ?? "standard"
        let isPro = LicenseManager.shared.isPro
        let showTemp = UserDefaults.standard.bool(forKey: "showTempInMenuBar")
        let showPercent = UserDefaults.standard.bool(forKey: "showPercentInMenuBar")
        let showWatts = isPro && UserDefaults.standard.bool(forKey: "showWattsInMenuBar")
        let showETA = isPro && UserDefaults.standard.bool(forKey: "showETAInMenuBar")
        let tempUnit = UserDefaults.standard.string(forKey: "temperatureUnit") ?? "C"

        // Set icon based on style
        switch iconStyle {
        case "circle":
            button.image = drawBatteryCircle(percent: s.percent, isCharging: s.isCharging)
        case "vertical":
            button.image = drawBatteryVertical(percent: s.percent, isCharging: s.isCharging)
        default: // "standard"
            button.image = NSImage(systemSymbolName: symbol(for: s), accessibilityDescription: "battery")
            if let img = button.image {
                let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .medium)
                button.image = img.withSymbolConfiguration(config)
            }
        }

        if let flash = scrollFlashText {
            button.title = " " + flash
            return
        }

        // Build title string
        var parts: [String] = []
        
        if showPercent {
            parts.append("\(s.percent)%")
        }

        if showWatts, let watts = s.watts, abs(watts) >= 0.5 {
            parts.append(String(format: "%.0fW", abs(watts)))
        }

        if showTemp, let tempC = s.temperatureC {
            if tempUnit == "F" {
                parts.append(String(format: "%.1f°F", tempC * 9.0 / 5.0 + 32.0))
            } else {
                parts.append(String(format: "%.1f°C", tempC))
            }
        }

        if showETA, let compactETA = model.compactETAToLimit {
            parts.append(compactETA)
        }

        if parts.isEmpty {
            button.title = ""
        } else {
            let isHeatProtecting = UserDefaults.standard.bool(forKey: "isHeatProtecting")
            let isForceDischarging = UserDefaults.standard.bool(forKey: "isForceDischarging")
            let isTopUpActive = UserDefaults.standard.bool(forKey: "isTopUpActive")
            let isSailing = UserDefaults.standard.bool(forKey: "isSailing")
            
            var finalTitle = parts.joined(separator: "  ")
            if isHeatProtecting {
                finalTitle = "🌡️ " + finalTitle
            } else if isForceDischarging {
                finalTitle = "↓ " + finalTitle
            } else if isTopUpActive {
                finalTitle = "↑ " + finalTitle
            } else if isSailing {
                finalTitle = "⛵️ " + finalTitle
            }
            
            button.title = " " + finalTitle
        }
    }
    
    private func drawBatteryCircle(percent: Int, isCharging: Bool) -> NSImage {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size)
        
        image.lockFocus()
        
        let rect = NSRect(origin: .zero, size: size).insetBy(dx: 1.5, dy: 1.5)
        let trackPath = NSBezierPath(ovalIn: rect)
        
        // Draw track
        NSColor.tertiaryLabelColor.setStroke()
        trackPath.lineWidth = 1.5
        trackPath.stroke()
        
        // Draw progress
        let progressPath = NSBezierPath()
        let center = NSPoint(x: size.width / 2, y: size.height / 2)
        let radius = rect.width / 2
        
        progressPath.appendArc(
            withCenter: center,
            radius: radius,
            startAngle: 90,
            endAngle: 90 - (CGFloat(percent) / 100.0) * 360.0,
            clockwise: true
        )
        
        progressPath.lineWidth = 1.5
        progressPath.lineCapStyle = .round
        
        NSColor.labelColor.setStroke()
        progressPath.stroke()
        
        if isCharging {
            if let bolt = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil) {
                let boltSize = NSSize(width: 7, height: 9)
                let boltRect = NSRect(
                    x: center.x - boltSize.width/2,
                    y: center.y - boltSize.height/2,
                    width: boltSize.width,
                    height: boltSize.height
                )
                bolt.draw(in: boltRect)
            }
        }
        
        image.unlockFocus()
        image.isTemplate = true
        
        return image
    }

    private func drawBatteryVertical(percent: Int, isCharging: Bool) -> NSImage {
        let size = NSSize(width: 12, height: 16)
        let image = NSImage(size: size)
        
        image.lockFocus()
        
        // Battery Body
        let bodyRect = NSRect(x: 1, y: 1, width: 10, height: 13)
        let bodyPath = NSBezierPath(roundedRect: bodyRect, xRadius: 1, yRadius: 1)
        
        // Battery Cap (top)
        let capRect = NSRect(x: 4, y: 14, width: 4, height: 1.5)
        let capPath = NSBezierPath(rect: capRect)
        
        NSColor.tertiaryLabelColor.setStroke()
        bodyPath.lineWidth = 1.0
        bodyPath.stroke()
        
        NSColor.tertiaryLabelColor.setFill()
        capPath.fill()
        
        // Draw progress (bottom up)
        let innerRect = bodyRect.insetBy(dx: 1.5, dy: 1.5)
        let progressHeight = max(0, innerRect.height * CGFloat(percent) / 100.0)
        
        if progressHeight > 0 {
            let progressRect = NSRect(x: innerRect.minX, y: innerRect.minY, width: innerRect.width, height: progressHeight)
            let progressPath = NSBezierPath(roundedRect: progressRect, xRadius: 0.5, yRadius: 0.5)
            NSColor.labelColor.setFill()
            progressPath.fill()
        }
        
        if isCharging {
            if let bolt = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil) {
                let boltSize = NSSize(width: 6, height: 8)
                let center = NSPoint(x: size.width / 2, y: bodyRect.midY)
                let boltRect = NSRect(
                    x: center.x - boltSize.width/2,
                    y: center.y - boltSize.height/2,
                    width: boltSize.width,
                    height: boltSize.height
                )
                
                if percent > 50 {
                    bolt.isTemplate = false
                    NSColor.windowBackgroundColor.setFill()
                    bolt.draw(in: boltRect, from: .zero, operation: .destinationOut, fraction: 1.0)
                } else {
                    bolt.draw(in: boltRect)
                }
            }
        }
        
        image.unlockFocus()
        image.isTemplate = true
        
        return image
    }

    private func symbol(for s: BatterySnapshot) -> String {
        let isTopUpActive = UserDefaults.standard.bool(forKey: "isTopUpActive")
        let isForceDischarging = UserDefaults.standard.bool(forKey: "isForceDischarging")
        let primaryRaw = UserDefaults.standard.integer(forKey: "primaryChargeLimit")
        let primaryLimit = primaryRaw == 0 ? 80 : primaryRaw

        if isForceDischarging { return "battery.50" }
        if s.isCharging || (isTopUpActive && s.isPluggedIn && !s.isFull) { return "battery.100.bolt" }
        if s.isPluggedIn && s.percent >= primaryLimit && primaryLimit < 100 { return "battery.100" }
        
        let level: String
        switch s.percent {
        case ..<13:  level = "battery.0"
        case ..<38:  level = "battery.25"
        case ..<63:  level = "battery.50"
        case ..<88:  level = "battery.75"
        default:     level = "battery.100"
        }
        return level
    }

    @objc func handleStatusItemClick(_ sender: AnyObject?) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || (event.type == .leftMouseUp && event.modifierFlags.contains(.control)) {
            showQuickMenu()
        } else {
            togglePopover(sender)
        }
    }

    private func showQuickMenu() {
        let menu = NSMenu()
        let defaults = UserDefaults.standard
        let primaryRaw = defaults.integer(forKey: "primaryChargeLimit")
        let primaryLimit = primaryRaw == 0 ? 80 : primaryRaw
        let isTopUp = defaults.bool(forKey: "isTopUpActive")
        let isFD = defaults.bool(forKey: "isForceDischarging")
        let pct = model.snapshot?.percent ?? 0

        let statusTitle = NSMenuItem(
            title: "\(pct)% · \(isTopUp ? "Top-Up 100%" : "Limit \(primaryLimit)%")",
            action: nil,
            keyEquivalent: ""
        )
        statusTitle.isEnabled = false
        menu.addItem(statusTitle)
        menu.addItem(.separator())

        for value in [60, 70, 80, 90, 100] {
            let item = NSMenuItem(title: "Limit \(value)%", action: #selector(quickSetLimit(_:)), keyEquivalent: "")
            item.target = self
            item.tag = value
            item.state = (!isTopUp && primaryLimit == value) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let topUpItem = NSMenuItem(
            title: isTopUp ? "Cancel Top-Up" : "Top-Up to 100% Once",
            action: #selector(quickToggleTopUp),
            keyEquivalent: ""
        )
        topUpItem.target = self
        menu.addItem(topUpItem)

        let profilesMenu = NSMenu()
        let availableProfiles = LicenseManager.shared.isPro ? GlideProfile.allCases : GlideProfile.freeCases
        for p in availableProfiles {
            let pi = NSMenuItem(title: p.displayName, action: #selector(quickApplyProfile(_:)), keyEquivalent: "")
            pi.target = self
            pi.representedObject = p.rawValue
            profilesMenu.addItem(pi)
        }
        let profilesParent = NSMenuItem(title: "Profiles", action: nil, keyEquivalent: "")
        profilesParent.submenu = profilesMenu
        menu.addItem(profilesParent)

        if LicenseManager.shared.isPro {
            let fdItem = NSMenuItem(title: "Force Discharge", action: #selector(quickToggleForceDischarge), keyEquivalent: "")
            fdItem.target = self
            fdItem.state = isFD ? .on : .off
            menu.addItem(fdItem)
        }

        menu.addItem(.separator())

        let openItem = NSMenuItem(title: "Open Glide", action: #selector(showPopover), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let quitItem = NSMenuItem(title: "Quit Glide", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        if let button = statusItem?.button {
            if popover.isShown {
                popover.performClose(nil)
            }
            statusItem?.menu = menu
            button.performClick(nil)
            statusItem?.menu = nil
        }
    }

    @objc private func quickSetLimit(_ sender: NSMenuItem) {
        let value = sender.tag
        let defaults = UserDefaults.standard
        defaults.set(false, forKey: "isTopUpActive")
        defaults.set(false, forKey: "topUpNotified")
        defaults.set(false, forKey: "isSailing")
        defaults.set(value, forKey: "primaryChargeLimit")
        defaults.removeObject(forKey: "activeProfile")
        if defaults.bool(forKey: "sailingEnabled") {
            let delta = max(3, min(20, defaults.integer(forKey: "sailingDelta") == 0 ? 5 : defaults.integer(forKey: "sailingDelta")))
            defaults.set(max(20, value - delta), forKey: "sailingLowerLimit")
        }
        daemon.setLimit(value, persist: true)
    }

    @objc private func quickToggleTopUp() {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "isTopUpActive") {
            defaults.set(false, forKey: "isTopUpActive")
            defaults.set(false, forKey: "topUpNotified")
            let raw = defaults.integer(forKey: "primaryChargeLimit")
            daemon.setLimit(raw == 0 ? 80 : raw, persist: true)
        } else {
            defaults.set(true, forKey: "isTopUpActive")
            defaults.set(false, forKey: "topUpNotified")
            defaults.set(false, forKey: "isSailing")
            daemon.setLimit(100, persist: false)
        }
    }

    @objc private func quickApplyProfile(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let profile = GlideProfile(rawValue: raw) else { return }
        profile.apply()
    }

    @objc private func quickToggleForceDischarge() {
        guard LicenseManager.shared.isPro else { return }
        let defaults = UserDefaults.standard
        let next = !defaults.bool(forKey: "forceDischargeEnabled")
        defaults.set(next, forKey: "forceDischargeEnabled")
        if !next {
            defaults.set(false, forKey: "isForceDischarging")
            daemon.setForceDischarge(false)
        }
    }

    private func setupShortcuts() {
        ShortcutManager.shared.onAction = { [weak self] action in
            guard let self else { return }
            if action.isProOnly && !LicenseManager.shared.isPro { return }
            switch action {
            case .toggleTopUp:
                self.quickToggleTopUp()
                let isTopUp = UserDefaults.standard.bool(forKey: "isTopUpActive")
                self.flashMenuBarText(isTopUp ? "Top-Up 100%" : "Limit restored")
            case .toggleForceDischarge:
                guard LicenseManager.shared.isPro else { return }
                self.quickToggleForceDischarge()
                let fd = UserDefaults.standard.bool(forKey: "forceDischargeEnabled")
                self.flashMenuBarText(fd ? "Discharging" : "Discharge off")
            case .cycleProfile:
                let list = LicenseManager.shared.isPro ? GlideProfile.allCases : GlideProfile.freeCases
                let currentRaw = UserDefaults.standard.string(forKey: "activeProfile")
                let nextIndex: Int
                if let currentRaw, let idx = list.firstIndex(where: { $0.rawValue == currentRaw }) {
                    nextIndex = (idx + 1) % list.count
                } else {
                    nextIndex = 0
                }
                let next = list[nextIndex]
                next.apply()
                self.flashMenuBarText(next.displayName)
            case .openPopover:
                self.togglePopover(self.statusItem?.button)
            }
        }
        ShortcutManager.shared.start()
    }

    private func installScrollMonitor() {
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return }
            guard UserDefaults.standard.bool(forKey: "menuBarScrollLimitEnabled") else { return }
            guard let button = self.statusItem?.button,
                  let window = button.window else { return }
            let buttonRect = window.convertToScreen(button.convert(button.bounds, to: nil))
            guard buttonRect.contains(NSEvent.mouseLocation) else { return }
            Task { @MainActor in
                guard LicenseManager.shared.isPro else { return }
                self.handleMenuBarScroll(deltaY: event.scrollingDeltaY, hasPrecise: event.hasPreciseScrollingDeltas)
            }
        }
    }

    private func handleMenuBarScroll(deltaY: CGFloat, hasPrecise: Bool) {
        let threshold: CGFloat = hasPrecise ? 14.0 : 0.5
        scrollAccumulator += deltaY
        guard abs(scrollAccumulator) >= threshold else { return }

        let step = scrollAccumulator > 0 ? 5 : -5
        scrollAccumulator = 0

        let defaults = UserDefaults.standard
        let currentRaw = defaults.integer(forKey: "primaryChargeLimit")
        let current = currentRaw == 0 ? 80 : currentRaw
        let minLimit = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 ? 60 : 20
        let next = max(minLimit, min(100, current + step))
        guard next != current else { return }

        defaults.set(false, forKey: "isTopUpActive")
        defaults.set(false, forKey: "topUpNotified")
        defaults.set(false, forKey: "isSailing")
        defaults.removeObject(forKey: "activeProfile")
        defaults.set(next, forKey: "primaryChargeLimit")
        if defaults.bool(forKey: "sailingEnabled") {
            let delta = max(3, min(20, defaults.integer(forKey: "sailingDelta") == 0 ? 5 : defaults.integer(forKey: "sailingDelta")))
            defaults.set(max(20, next - delta), forKey: "sailingLowerLimit")
        }
        daemon.setLimit(next, persist: true)
        flashMenuBarText("Limit \(next)%")
    }

    private func flashMenuBarText(_ text: String) {
        scrollFlashTimer?.invalidate()
        scrollFlashText = text
        if let s = model.snapshot {
            updateStatusItem(s)
        }
        scrollFlashTimer = Timer.scheduledTimer(withTimeInterval: 1.4, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.scrollFlashText = nil
                if let s = self.model.snapshot {
                    self.updateStatusItem(s)
                }
            }
        }
    }

    @objc func togglePopover(_ sender: AnyObject?) {
        if let button = statusItem?.button {
            if popover.isShown {
                popover.performClose(sender)
            } else {
                popover.show(relativeTo: button.bounds, of: button, preferredEdge: NSRectEdge.minY)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }
    
    @objc func showPopover() {
        // Don't show the popover if onboarding is still active
        if let onboarding = onboardingWindow, onboarding.isVisible { return }
        if !popover.isShown {
            togglePopover(statusItem?.button)
        }
    }
    
    // MARK: - NSPopoverDelegate
    
    func popoverWillShow(_ notification: Notification) {
        model.setUIVisibility(true)
        LicenseManager.shared.refreshTrialIfActive()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            if let popover = self?.popover, popover.isShown {
                popover.performClose(nil)
            }
        }
    }
    
    func popoverDidClose(_ notification: Notification) {
        model.setUIVisibility(false)
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }
}
import Foundation
import UserNotifications

@MainActor
class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()
    
    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
        requestAuthorization()
    }
    
    func requestAuthorization() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error = error {
                NSLog("[Glide] Notification authorization error: \(error.localizedDescription)")
            } else {
                NSLog("[Glide] Notification authorization granted: \(granted)")
            }
        }
        
        let approveAction = UNNotificationAction(identifier: "APPROVE_CALIBRATION", title: "Start Calibration", options: .foreground)
        let denyAction = UNNotificationAction(identifier: "DENY_CALIBRATION", title: "Not Now", options: .destructive)
        let category = UNNotificationCategory(identifier: "CALIBRATION_INVITE", actions: [approveAction, denyAction], intentIdentifiers: [], options: [])
        
        center.setNotificationCategories([category])
    }
    
    func sendNotification(title: String, body: String, identifier: String = UUID().uuidString, categoryIdentifier: String? = nil) {
        let isEnabled = UserDefaults.standard.bool(forKey: "systemNotifications")
        guard isEnabled else { return }
        
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let cat = categoryIdentifier {
            content.categoryIdentifier = cat
        }
        
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        
        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                NSLog("[Glide] Failed to send notification: \(error.localizedDescription)")
            } else {
                NSLog("[Glide] Notification sent: \(title)")
            }
        }
    }
    
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
    
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.actionIdentifier == "APPROVE_CALIBRATION" {
            DispatchQueue.main.async {
                let defaults = UserDefaults.standard
                defaults.set(1, forKey: "calibrationPhase")
                defaults.set(true, forKey: "calibrationCycleEnabled")
                defaults.set(Date().timeIntervalSince1970, forKey: "lastCalibrationDate")
            }
        } else if response.actionIdentifier == "DENY_CALIBRATION" {
            DispatchQueue.main.async {
                // Postpone for another day
                let defaults = UserDefaults.standard
                let tomorrow = Date().addingTimeInterval(86400).timeIntervalSince1970
                defaults.set(tomorrow, forKey: "lastCalibrationDate")
            }
        }
        completionHandler()
    }
}
