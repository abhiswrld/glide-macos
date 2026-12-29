import SwiftUI
import ServiceManagement
import GlideCore

struct OnboardingView: View {
    @State private var step: Int = 0
    private let totalSteps = 5

    // Step 1: Defaults
    @AppStorage("primaryChargeLimit") private var primaryChargeLimit: Int = 80
    @AppStorage("launchAtLogin") private var launchAtLogin: Bool = false

    // Step 2: Helper Install
    @State private var errorMsg: String?
    @State private var installing: Bool = false
    @State private var installStage: String = "Installing helper…"
    @State private var helperSuccess: Bool = false
    @State private var detectedEngine: String?

    // Step 3: Pro License
    @StateObject private var licenseManager = LicenseManager.shared
    @State private var licenseKey: String = ""
    @State private var isActivating: Bool = false
    @State private var activationError: String?

    var onComplete: () -> Void

    private var accentColor: Color {
        switch step {
        case 2: return helperSuccess ? GlideTheme.signalGreen : GlideTheme.blue
        case 3: return GlideTheme.pink
        default: return GlideTheme.signalGreen
        }
    }

    private var stepTransition: AnyTransition {
        .asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
        )
    }

    var body: some View {
        ZStack {
            // Layered native dark frosted background
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                .ignoresSafeArea()
            Color(red: 0.055, green: 0.055, blue: 0.065)
                .opacity(0.82)
                .ignoresSafeArea()
            RadialGradient(
                colors: [accentColor.opacity(0.16), Color.clear],
                center: UnitPoint(x: 0.5, y: 0.0),
                startRadius: 20,
                endRadius: 360
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.5), value: accentColor)

            VStack(spacing: 0) {
                // Header chrome: Back + Progress segments
                HStack(spacing: 12) {
                    if step > 0 && !installing {
                        Button {
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                                step -= 1
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 26, height: 26)
                                .background(Color.white.opacity(0.07))
                                .clipShape(Circle())
                                .overlay(Circle().stroke(Color.white.opacity(0.08), lineWidth: 0.5))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Spacer().frame(width: 26, height: 26)
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        ForEach(0..<totalSteps, id: \.self) { i in
                            Capsule()
                                .fill(i <= step ? accentColor : Color.white.opacity(0.12))
                                .frame(width: i == step ? 34 : 18, height: 4)
                                .animation(.spring(response: 0.35, dampingFraction: 0.82), value: step)
                        }
                    }

                    Spacer()

                    Text("\(step + 1)/\(totalSteps)")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                        .frame(width: 26, alignment: .trailing)
                }
                .padding(.horizontal, 28)
                .padding(.top, 30)
                .padding(.bottom, 10)

                // Active step view
                ZStack {
                    switch step {
                    case 0:
                        welcomeStep.transition(stepTransition)
                    case 1:
                        limitStep.transition(stepTransition)
                    case 2:
                        installHelperStep.transition(stepTransition)
                    case 3:
                        proStep.transition(stepTransition)
                    default:
                        readyStep.transition(stepTransition)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.spring(response: 0.42, dampingFraction: 0.86), value: step)
            }
        }
        .frame(width: 560, height: 530)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 0.75)
        )
        .preferredColorScheme(.dark)
    }

    // MARK: - Step 0: Welcome

    private var welcomeStep: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)

            // Crisp custom Glide emblem (always renders cleanly in Xcode & release builds)
            glideEmblem
                .padding(.bottom, 22)

            VStack(spacing: 10) {
                Text("Welcome to Glide")
                    .font(.system(size: 32, weight: .bold))
                    .tracking(-0.6)

                Text("Hardware charge limiting and battery health tracking,\nbuilt natively for your Mac’s menu bar.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
            }
            .padding(.bottom, 28)

            // Airy 3-column highlight row
            HStack(spacing: 12) {
                highlightTile(
                    icon: "battery.75percent",
                    color: GlideTheme.signalGreen,
                    title: "Charge Limits",
                    detail: "Sequoia, Tahoe & 27"
                )
                highlightTile(
                    icon: "thermometer.medium",
                    color: GlideTheme.orange,
                    title: "Protection",
                    detail: "Heat & sailing guard"
                )
                highlightTile(
                    icon: "chart.xyaxis.line",
                    color: GlideTheme.teal,
                    title: "Live Telemetry",
                    detail: "Power flow & history"
                )
            }
            .padding(.horizontal, 36)

            Spacer(minLength: 24)

            primaryButton("Get Started", fill: .white, ink: .black) {
                step = 1
            }
            .padding(.bottom, 38)
        }
    }

    private var glideEmblem: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 21, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.086, green: 0.114, blue: 0.098),
                            Color(red: 0.063, green: 0.082, blue: 0.073),
                            Color(red: 0.035, green: 0.043, blue: 0.039)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 92, height: 92)
                .overlay(
                    RadialGradient(
                        colors: [GlideTheme.signalGreen.opacity(0.32), .clear],
                        center: UnitPoint(x: 0.65, y: 0.35),
                        startRadius: 2,
                        endRadius: 56
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 21, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.24), Color.white.opacity(0.06)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: GlideTheme.signalGreen.opacity(0.22), radius: 22, y: 10)

            // Dashed charge-limit threshold line
            Path { path in
                path.move(to: CGPoint(x: 17, y: 32))
                path.addLine(to: CGPoint(x: 38, y: 32))
            }
            .stroke(GlideTheme.signalGreen.opacity(0.30), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2.5, 3.5]))
            .frame(width: 92, height: 92)

            // Primary Glide curve mark
            Path { path in
                path.move(to: CGPoint(x: 19, y: 64))
                path.addCurve(
                    to: CGPoint(x: 52, y: 32),
                    control1: CGPoint(x: 33, y: 64),
                    control2: CGPoint(x: 37, y: 32)
                )
                path.addLine(to: CGPoint(x: 73, y: 32))
            }
            .stroke(
                LinearGradient(
                    colors: [
                        Color(red: 0.95, green: 0.99, blue: 0.97),
                        Color(red: 0.58, green: 0.96, blue: 0.68),
                        GlideTheme.signalGreen
                    ],
                    startPoint: .bottomLeading,
                    endPoint: .topTrailing
                ),
                style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round)
            )
            .shadow(color: GlideTheme.signalGreen.opacity(0.55), radius: 8, y: 1)
            .frame(width: 92, height: 92)

            // Subtle lower floor line
            Path { path in
                path.move(to: CGPoint(x: 51, y: 64))
                path.addLine(to: CGPoint(x: 73, y: 64))
            }
            .stroke(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .frame(width: 92, height: 92)

            // Hold-point dot
            Circle()
                .fill(Color(red: 0.97, green: 1.0, blue: 0.98))
                .frame(width: 6, height: 6)
                .shadow(color: .white.opacity(0.8), radius: 3)
                .position(x: 73, y: 32)
                .frame(width: 92, height: 92)
        }
        .frame(width: 92, height: 92)
    }

    private func highlightTile(icon: String, color: Color, title: String, detail: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 36, height: 36)
                .background(color.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(spacing: 3) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .padding(.horizontal, 8)
        .background(Color.white.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
        )
    }

    // MARK: - Step 1: Daily Charge Limit

    private var limitStep: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)

            VStack(spacing: 8) {
                Text("Choose your daily limit")
                    .font(.system(size: 28, weight: .bold))
                    .tracking(-0.4)
                Text("You can adjust this anytime from the menu bar.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 26)

            VStack(spacing: 18) {
                HStack(alignment: .firstTextBaseline) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(primaryChargeLimit)")
                            .font(.system(size: 56, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("%")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(limitAdvice)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(limitColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(limitColor.opacity(0.14))
                        .clipShape(Capsule())
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08)).frame(height: 14)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [GlideTheme.signalGreen, limitColor],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(20, geo.size.width * CGFloat(primaryChargeLimit) / 100), height: 14)
                            .animation(.spring(response: 0.32, dampingFraction: 0.8), value: primaryChargeLimit)
                    }
                }
                .frame(height: 14)

                HStack(spacing: 8) {
                    ForEach([60, 70, 80, 90, 100], id: \.self) { p in
                        Button {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                primaryChargeLimit = p
                            }
                        } label: {
                            Text("\(p)%")
                                .font(.subheadline.weight(.bold))
                                .monospacedDigit()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(
                                    Capsule()
                                        .fill(primaryChargeLimit == p ? Color.white : Color.white.opacity(0.06))
                                )
                                .foregroundStyle(primaryChargeLimit == p ? .black : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: 420)
            .background(Color.white.opacity(0.045))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.09), lineWidth: 0.5)
            )
            .padding(.bottom, 14)

            HStack(spacing: 10) {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .font(.body)
                    .foregroundStyle(GlideTheme.signalGreen)
                Text("Launch Glide at login")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Toggle("", isOn: Binding(
                    get: { launchAtLogin },
                    set: { on in
                        launchAtLogin = on
                        do {
                            if on {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                        } catch {
                            NSLog("[Glide] Launch at login error: \(error)")
                        }
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: 420)
            .background(Color.white.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(0.07), lineWidth: 0.5)
            )

            Spacer(minLength: 24)

            primaryButton("Continue", fill: .white, ink: .black) {
                step = 2
            }
            .padding(.bottom, 38)
        }
        .padding(.horizontal, 32)
    }

    private var limitAdvice: String {
        switch primaryChargeLimit {
        case ...60: return "Mostly plugged in"
        case 70: return "Desk setup"
        case 80: return "Sweet spot"
        case 90: return "Extra buffer"
        default: return "No limit"
        }
    }

    private var limitColor: Color {
        switch primaryChargeLimit {
        case ...80: return GlideTheme.signalGreen
        case 90: return GlideTheme.orange
        default: return .secondary
        }
    }

    // MARK: - Step 2: Install Helper

    private var installHelperStep: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)

            ZStack {
                Circle()
                    .fill((helperSuccess ? GlideTheme.signalGreen : GlideTheme.blue).opacity(0.14))
                    .frame(width: 84, height: 84)
                if installing {
                    ProgressView()
                        .controlSize(.large)
                } else {
                    Image(systemName: helperSuccess ? "checkmark.shield.fill" : "lock.shield.fill")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(helperSuccess ? GlideTheme.signalGreen : GlideTheme.blue)
                }
            }
            .padding(.bottom, 22)

            VStack(spacing: 10) {
                Text(helperSuccess ? "Helper Connected" : "Enable Hardware Control")
                    .font(.system(size: 28, weight: .bold))
                    .tracking(-0.4)

                Text(helperSuccess
                     ? "Your Mac is ready for hardware-level charge limiting."
                     : installing
                     ? installStage
                     : "Glide installs a tiny background helper so it can manage charging safely. macOS will ask for your password once.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 400)
            }
            .padding(.bottom, 22)

            if helperSuccess, let engine = detectedEngine {
                HStack(spacing: 8) {
                    Circle().fill(GlideTheme.signalGreen).frame(width: 7, height: 7)
                    Text("Engine: \(engine)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(GlideTheme.signalGreen)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text("Limit \(primaryChargeLimit)%")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(GlideTheme.signalGreen.opacity(0.12))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(GlideTheme.signalGreen.opacity(0.25), lineWidth: 0.5))
            }

            if let err = errorMsg {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(err)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(GlideTheme.signalRed)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(GlideTheme.signalRed.opacity(0.13))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .frame(maxWidth: 410)
            }

            Spacer(minLength: 24)

            if helperSuccess {
                primaryButton("Continue", fill: GlideTheme.signalGreen, ink: .black) {
                    step = 3
                }
                .padding(.bottom, 38)
            } else {
                VStack(spacing: 12) {
                    Button {
                        installHelper()
                    } label: {
                        Text(installing ? "Installing…" : "Install Helper")
                            .font(.body.weight(.semibold))
                            .frame(width: 240, height: 46)
                            .background(Color.white)
                            .foregroundStyle(.black)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(installing)

                    Button("Skip for now") {
                        step = 3
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.tertiary)
                    .buttonStyle(.plain)
                    .disabled(installing)
                }
                .padding(.bottom, 26)
            }
        }
        .padding(.horizontal, 32)
    }

    // MARK: - Step 3: Optional Pro License

    private var proStep: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)

            ZStack {
                Circle()
                    .fill(GlideTheme.pink.opacity(0.14))
                    .frame(width: 72, height: 72)
                Image(systemName: "sparkles")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(GlideTheme.pink)
            }
            .padding(.bottom, 18)

            VStack(spacing: 8) {
                Text("Unlock Glide Pro")
                    .font(.system(size: 28, weight: .bold))
                    .tracking(-0.4)
                Text("Optional one-time upgrade. Free forever for core limiting.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.bottom, 20)

            // Compact Pro feature pills
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                proChip("Sailing", icon: "wind")
                proChip("Heat Guard", icon: "thermometer.sun.fill")
                proChip("Schedules", icon: "brain.head.profile")
                proChip("Discharge", icon: "minus.circle")
                proChip("Calibration", icon: "arrow.triangle.2.circlepath")
                proChip("MagSafe LED", icon: "lightbulb.fill")
            }
            .frame(maxWidth: 380)
            .padding(.bottom, 20)

            VStack(spacing: 10) {
                TextField("XXXX-XXXX-XXXX-XXXX", text: $licenseKey)
                    .textFieldStyle(.plain)
                    .font(.system(.callout, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(Color.white.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 1)
                    )
                    .frame(maxWidth: 330)
                    .disabled(isActivating)

                if let error = activationError {
                    Text(error.contains("license_key not found") ? "Invalid license key." : error)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(GlideTheme.signalRed)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 330)
                }

                Link("Get a license — $10 once ↗", destination: URL(string: "https://glide-macos.vercel.app/#pricing")!)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 18)

            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    Button("Maybe Later") {
                        step = 4
                    }
                    .buttonStyle(.plain)
                    .font(.body.weight(.medium))
                    .frame(width: 140, height: 44)
                    .background(Color.white.opacity(0.08))
                    .clipShape(Capsule())
                    .disabled(isActivating)

                    Button(action: activatePro) {
                        if isActivating {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("Activate")
                                .font(.body.weight(.semibold))
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(width: 140, height: 44)
                    .background(licenseKey.trimmingCharacters(in: .whitespaces).isEmpty ? Color.white.opacity(0.18) : GlideTheme.pink)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                    .disabled(licenseKey.trimmingCharacters(in: .whitespaces).isEmpty || isActivating)
                }

                if licenseManager.canStartTrial {
                    Button("Try Pro free for 7 days") {
                        licenseManager.startTrial()
                        step = 4
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(GlideTheme.signalGreen)
                }
            }
            .padding(.bottom, 30)
        }
        .padding(.horizontal, 32)
        .onChange(of: licenseManager.status) { _, newStatus in
            if case .licensed = newStatus {
                step = 4
            }
        }
    }

    private func proChip(_ label: String, icon: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(GlideTheme.pink)
            Text(label)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.04))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.07), lineWidth: 0.5))
    }

    // MARK: - Step 4: Ready

    private var readyStep: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 16)

            // Crisp simulated macOS menu bar
            VStack(spacing: 12) {
                HStack(spacing: 14) {
                    Image(systemName: "wifi")
                    Image(systemName: "magnifyingglass")
                    Image(systemName: "switch.2")
                    HStack(spacing: 5) {
                        Image(systemName: "battery.75percent")
                            .foregroundStyle(GlideTheme.signalGreen)
                        Text("\(primaryChargeLimit)%")
                            .font(.caption.weight(.bold))
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(GlideTheme.signalGreen.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(GlideTheme.signalGreen.opacity(0.45), lineWidth: 0.75)
                    )
                    Text("9:41")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                }
                .font(.caption)
                .padding(.horizontal, 16)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.1), lineWidth: 0.5)
                )

                Text("Click the Glide icon anytime in your top-right menu bar")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.bottom, 28)

            VStack(spacing: 10) {
                Text("You’re all set")
                    .font(.system(size: 32, weight: .bold))
                    .tracking(-0.6)

                Text("Holding your battery at \(primaryChargeLimit)%\(detectedEngine.map { " via \($0)" } ?? "").")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            Spacer(minLength: 24)

            primaryButton("Open Glide", fill: GlideTheme.signalGreen, ink: .black) {
                onComplete()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    NotificationCenter.default.post(name: NSNotification.Name("ResetToBatteryTab"), object: nil)
                    NotificationCenter.default.post(name: NSNotification.Name("OpenPopover"), object: nil)
                }
            }
            .padding(.bottom, 38)
        }
        .padding(.horizontal, 32)
    }

    // MARK: - Helpers

    private func primaryButton(_ title: String, fill: Color, ink: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .frame(width: 240, height: 46)
                .background(fill)
                .foregroundStyle(ink)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func activatePro() {
        activationError = nil
        isActivating = true
        Task {
            do {
                try await licenseManager.activateLicense(key: licenseKey)
                isActivating = false
                step = 4
            } catch {
                activationError = error.localizedDescription
                isActivating = false
            }
        }
    }

    private func friendlyEngine(from pingReply: String) -> String {
        guard let open = pingReply.lastIndex(of: "("),
              let close = pingReply.lastIndex(of: ")"),
              open < close else { return "Connected" }
        let raw = String(pingReply[pingReply.index(after: open)..<close])
        switch raw {
        case "nativePowerUI": return "PowerUI"
        case "smcFirmware": return "SMC (bfF0)"
        case "smcLegacyCHTE": return "SMC (CHTE)"
        case "smcLegacyCH0B": return "SMC (CH0B)"
        case "smcLegacyBCLM": return "SMC (BCLM)"
        case "smcAdapter": return "Adapter"
        default: return raw
        }
    }

    private func verifyDaemonAlive(retryCount: Int = 0) {
        installStage = "Verifying hardware connection…"
        let conn = NSXPCConnection(machServiceName: GlideXPC.serviceName, options: .privileged)
        conn.remoteObjectInterface = NSXPCInterface(with: GlideDaemonProtocol.self)
        conn.resume()

        let proxy = conn.remoteObjectProxyWithErrorHandler { err in
            DispatchQueue.main.async {
                conn.invalidate()
                if retryCount < 12 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                        self.verifyDaemonAlive(retryCount: retryCount + 1)
                    }
                } else {
                    self.installing = false
                    self.errorMsg = "Helper could not be reached: \(err.localizedDescription)"
                }
            }
        }

        guard let daemon = proxy as? GlideDaemonProtocol else { return }
        let chosenLimit = primaryChargeLimit

        daemon.ping { reply in
            let engineLabel = self.friendlyEngine(from: reply)
            daemon.setLimit(chosenLimit) { _ in
                DispatchQueue.main.async {
                    conn.invalidate()
                    self.detectedEngine = engineLabel
                    self.installing = false
                    DaemonModel.shared?.connect()
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) {
                        self.helperSuccess = true
                    }
                    AppDelegate.shared?.bringOnboardingToFront()
                }
            }
        }
    }

    private func installHelper() {
        let bundlePath = Bundle.main.bundlePath
        let daemonSource = "\(bundlePath)/Contents/MacOS/glide-daemon"
        let plistSource = "\(bundlePath)/Contents/Library/LaunchDaemons/com.abhinav.glide-daemon.plist"

        let script = """
        do shell script "launchctl bootout system/com.abhinav.glide-daemon 2>/dev/null || launchctl unload -w /Library/LaunchDaemons/com.abhinav.glide-daemon.plist 2>/dev/null || true; rm -f /Library/PrivilegedHelperTools/glide-daemon 2>/dev/null || true; mkdir -p /Library/PrivilegedHelperTools && cp -f '\(daemonSource)' /Library/PrivilegedHelperTools/glide-daemon && chown root:wheel /Library/PrivilegedHelperTools/glide-daemon && chmod 755 /Library/PrivilegedHelperTools/glide-daemon && cp -f '\(plistSource)' /Library/LaunchDaemons/com.abhinav.glide-daemon.plist && chown root:wheel /Library/LaunchDaemons/com.abhinav.glide-daemon.plist && chmod 644 /Library/LaunchDaemons/com.abhinav.glide-daemon.plist && (launchctl bootstrap system /Library/LaunchDaemons/com.abhinav.glide-daemon.plist 2>/dev/null || launchctl load -w /Library/LaunchDaemons/com.abhinav.glide-daemon.plist) && launchctl kickstart -k system/com.abhinav.glide-daemon" with administrator privileges
        """

        guard let appleScript = NSAppleScript(source: script) else {
            errorMsg = "Internal error preparing helper installer."
            return
        }

        installing = true
        installStage = "Waiting for administrator approval…"
        errorMsg = nil

        DispatchQueue.global(qos: .userInitiated).async {
            var error: NSDictionary?
            appleScript.executeAndReturnError(&error)

            DispatchQueue.main.async {
                // Always restore focus reliably after SecurityAgent closes.
                AppDelegate.shared?.bringOnboardingToFront()

                if let err = error {
                    self.installing = false
                    let errorNumber = err[NSAppleScript.errorNumber] as? Int
                    if errorNumber == -128 {
                        self.errorMsg = "Password prompt was canceled."
                    } else {
                        let msg = err[NSAppleScript.errorMessage] as? String ?? "Unknown error"
                        self.errorMsg = "Failed to install helper: \(msg)"
                    }
                } else {
                    self.verifyDaemonAlive()
                }
            }
        }
    }
}
