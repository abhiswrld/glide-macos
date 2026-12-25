import SwiftUI

struct ScheduleDashboardView: View {
    @ObservedObject private var smartCharging = SmartChargingModel.shared
    @AppStorage("primaryChargeLimit") private var primaryChargeLimit: Int = 80
    @AppStorage("smartPrechargeLeadMinutes") private var smartPrechargeLeadMinutes: Int = 90
    @State private var selectedWeekday: Int = 2 // Default Monday

    private let days = [
        (2, "MON"),
        (3, "TUE"),
        (4, "WED"),
        (5, "THU"),
        (6, "FRI"),
        (7, "SAT"),
        (1, "SUN"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            // Header
            VStack(spacing: 6) {
                Text("Smart Charging")
                    .font(.title.weight(.bold))
                    .padding(.top, 24)

                Text("Glide holds at \(primaryChargeLimit)% and pre-charges \(smartPrechargeLeadMinutes) minutes before you unplug.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)

                HStack(spacing: 4) {
                    Text("Lead time")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.tertiary)
                        .padding(.trailing, 4)
                    ForEach([30, 60, 90, 120, 180], id: \.self) { mins in
                        Button {
                            smartPrechargeLeadMinutes = mins
                            smartCharging.calculateNextUnplug()
                        } label: {
                            Text(mins >= 60 && mins % 60 == 0 ? "\(mins / 60)h" : "\(mins)m")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule()
                                        .fill(smartPrechargeLeadMinutes == mins ? GlideTheme.purple : Color.white.opacity(0.06))
                                )
                                .foregroundStyle(smartPrechargeLeadMinutes == mins ? .white : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 4)
            }
            .padding(.bottom, 18)

            // Next Trigger Banner
            nextTriggerBanner
                .padding(.horizontal, 32)
                .padding(.bottom, 18)

            // Day Pill Picker
            HStack(spacing: 8) {
                ForEach(days, id: \.0) { (weekday, shortName) in
                    let hasManual = !(smartCharging.manualSchedule[weekday]?.isEmpty ?? true)
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                            selectedWeekday = weekday
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Text(shortName)
                                .font(.caption.weight(.bold))
                            Circle()
                                .fill(hasManual ? (selectedWeekday == weekday ? .white : GlideTheme.purple) : .clear)
                                .frame(width: 4, height: 4)
                        }
                        .foregroundStyle(selectedWeekday == weekday ? .white : .secondary)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(selectedWeekday == weekday ? GlideTheme.purple : Color.white.opacity(0.05))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 18)

            // Main Scrollable Content
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    let fullName = Calendar.current.weekdaySymbols[selectedWeekday - 1]
                    let schedules = (smartCharging.manualSchedule[selectedWeekday] ?? [])
                        .sorted { $0.timeSinceMidnight < $1.timeSinceMidnight }

                    timelineCard(schedules: schedules)

                    HStack {
                        Text("\(fullName.uppercased()) SCHEDULE")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !schedules.isEmpty && (2...6).contains(selectedWeekday) {
                            Button("Copy to Mon–Fri") {
                                smartCharging.copyDayToWeekdays(from: selectedWeekday)
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(GlideTheme.purple)
                            .buttonStyle(.plain)
                        }
                    }

                    if schedules.isEmpty {
                        VStack(spacing: 8) {
                            Text("No manual schedule for \(fullName).")
                                .font(.subheadline.weight(.semibold))
                            Text("Add a time block below, or let Glide learn when you unplug.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.vertical, 24)
                        .frame(maxWidth: .infinity)
                        .background(Color.white.opacity(0.03))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        VStack(spacing: 10) {
                            ForEach(schedules) { entry in
                                RoutineBlockView(
                                    weekday: selectedWeekday,
                                    entry: entry,
                                    manualSchedule: $smartCharging.manualSchedule
                                )
                            }
                        }
                    }

                    Button {
                        addSchedule()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill")
                            Text("Add Time Block")
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.vertical, 11)
                        .frame(maxWidth: .infinity)
                        .background(Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    learnedPatternsCard(for: selectedWeekday, fullName: fullName)
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 28)
            }
        }
        .frame(minWidth: 500, idealWidth: 580, maxWidth: .infinity, minHeight: 540, idealHeight: 620, maxHeight: .infinity)
        .background(VisualEffectView(material: .sidebar, blendingMode: .behindWindow))
        .onChange(of: smartCharging.manualSchedule) {
            smartCharging.saveManualSchedule()
        }
    }

    private var nextTriggerBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: smartCharging.predictionSource == .manual ? "calendar.badge.clock" : "brain.head.profile")
                .font(.title3)
                .foregroundStyle(GlideTheme.purple)
                .frame(width: 34, height: 34)
                .background(GlideTheme.purple.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                if let unplug = smartCharging.predictedUnplugTime,
                   let start = smartCharging.prechargeStartTime {
                    let level = smartCharging.predictedChargeLevel ?? 100
                    let tag = smartCharging.predictionSource == .manual ? "Manual" : "Learned"
                    Text("Next: \(level)% by \(shortTime(unplug)) · \(tag)")
                        .font(.subheadline.weight(.semibold))
                    Text("Holds at \(primaryChargeLimit)% until \(shortTime(start)), then tops up.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Waiting for a pattern")
                        .font(.subheadline.weight(.semibold))
                    Text("Unplug at a similar time twice, or add a manual block below.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding(12)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
        )
    }

    private func timelineCard(schedules: [ManualScheduleEntry]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                        .frame(height: 10)

                    ForEach(schedules) { entry in
                        let endFrac = max(0, min(1, entry.timeSinceMidnight / 86400))
                        let leadSec = Double(smartPrechargeLeadMinutes * 60)
                        let startFrac = max(0, endFrac - (leadSec / 86400.0))
                        let width = max(6, (endFrac - startFrac) * geo.size.width)
                        Capsule()
                            .fill(GlideTheme.purple)
                            .frame(width: width, height: 10)
                            .offset(x: startFrac * geo.size.width)

                        Circle()
                            .fill(Color.white)
                            .frame(width: 8, height: 8)
                            .offset(x: max(0, endFrac * geo.size.width - 4))
                    }
                }
            }
            .frame(height: 12)

            HStack {
                Text("12 AM")
                Spacer()
                Text("6 AM")
                Spacer()
                Text("12 PM")
                Spacer()
                Text("6 PM")
                Spacer()
                Text("12 AM")
            }
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.03))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func learnedPatternsCard(for weekday: Int, fullName: String) -> some View {
        let info = smartCharging.learnedSummary(for: weekday)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("LEARNED PATTERNS")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !smartCharging.events.isEmpty {
                    Button("Clear History") {
                        smartCharging.clearLearnedEvents()
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(GlideTheme.signalRed)
                    .buttonStyle(.plain)
                }
            }

            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(fullName): \(info.count) unplug\(info.count == 1 ? "" : "s") recorded")
                        .font(.subheadline.weight(.medium))
                    if let median = info.medianTime, let level = info.chargeLevel {
                        Text(info.isConfident
                             ? "Predictable around \(formattedTime(median)) (\(level)%)"
                             : "Needs consistent timing (median \(formattedTime(median)))")
                            .font(.caption)
                            .foregroundStyle(info.isConfident ? GlideTheme.signalGreen : .secondary)
                    } else {
                        Text("Total recorded: \(smartCharging.events.count) unplug event\(smartCharging.events.count == 1 ? "" : "s")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(12)
            .background(Color.white.opacity(0.03))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(.top, 6)
    }

    private func shortTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        let prefix = Calendar.current.isDateInToday(date) ? "" : "Tomorrow "
        return "\(prefix)\(formatter.string(from: date))"
    }

    private func formattedTime(_ interval: TimeInterval) -> String {
        let today = Calendar.current.startOfDay(for: Date())
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: today.addingTimeInterval(interval))
    }

    private func addSchedule() {
        let newEntry = ManualScheduleEntry(timeSinceMidnight: 8 * 3600, chargeLevel: 100)
        if smartCharging.manualSchedule[selectedWeekday] != nil {
            smartCharging.manualSchedule[selectedWeekday]?.append(newEntry)
        } else {
            smartCharging.manualSchedule[selectedWeekday] = [newEntry]
        }
    }
}

struct RoutineBlockView: View {
    let weekday: Int
    let entry: ManualScheduleEntry
    @Binding var manualSchedule: [Int: [ManualScheduleEntry]]

    @State private var isEditing: Bool = false
    @State private var time: Date = Date()
    @State private var limit: Double = 100

    private var minLimit: Double {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 ? 60 : 20
    }

    private var timeHour: Binding<Int> {
        Binding(
            get: {
                let h = Calendar.current.component(.hour, from: time)
                if h == 0 { return 12 }
                if h > 12 { return h - 12 }
                return h
            },
            set: { newHour in
                let currentAmPm = Calendar.current.component(.hour, from: time) >= 12 ? 1 : 0
                var h = newHour
                if h == 12 { h = 0 }
                let finalHour = h + (currentAmPm * 12)
                let mins = Calendar.current.component(.minute, from: time)
                if let d = Calendar.current.date(bySettingHour: finalHour, minute: mins, second: 0, of: time) {
                    time = d
                }
            }
        )
    }

    private var timeMinute: Binding<Int> {
        Binding(
            get: { Calendar.current.component(.minute, from: time) },
            set: { newMin in
                let h = Calendar.current.component(.hour, from: time)
                if let d = Calendar.current.date(bySettingHour: h, minute: newMin, second: 0, of: time) {
                    time = d
                }
            }
        )
    }

    private var timeAmPm: Binding<Int> {
        Binding(
            get: { Calendar.current.component(.hour, from: time) >= 12 ? 1 : 0 },
            set: { newAmPm in
                var h = Calendar.current.component(.hour, from: time)
                if newAmPm == 1 && h < 12 { h += 12 }
                if newAmPm == 0 && h >= 12 { h -= 12 }
                let mins = Calendar.current.component(.minute, from: time)
                if let d = Calendar.current.date(bySettingHour: h, minute: mins, second: 0, of: time) {
                    time = d
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isEditing.toggle()
                }
            } label: {
                HStack {
                    Text(formattedTime(entry.timeSinceMidnight))
                        .font(.title3.weight(.bold).monospacedDigit())

                    Spacer()

                    Rectangle()
                        .fill(Color.white.opacity(0.1))
                        .frame(height: 1)
                        .padding(.horizontal, 16)

                    Spacer()

                    Text("\(entry.chargeLevel)%")
                        .font(.title3.weight(.bold).monospacedDigit())

                    Image(systemName: "battery.100")
                        .foregroundStyle(GlideTheme.signalGreen)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(isEditing ? Color.white.opacity(0.08) : Color.white.opacity(0.03))
            }
            .buttonStyle(.plain)

            if isEditing {
                VStack(spacing: 14) {
                    HStack {
                        Text("Finish Charging By")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        HStack(spacing: 4) {
                            Picker("", selection: timeHour) {
                                ForEach(1...12, id: \.self) { h in Text("\(h)").tag(h) }
                            }
                            .frame(width: 55)

                            Text(":")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.secondary)

                            Picker("", selection: timeMinute) {
                                ForEach([0, 15, 30, 45], id: \.self) { m in Text(String(format: "%02d", m)).tag(m) }
                            }
                            .frame(width: 55)

                            Picker("", selection: timeAmPm) {
                                Text("AM").tag(0)
                                Text("PM").tag(1)
                            }
                            .frame(width: 55)
                        }
                        .labelsHidden()
                    }

                    HStack {
                        Text("Charge Limit")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Slider(value: $limit, in: minLimit...100, step: 5)
                            .frame(width: 150)
                        Text("\(Int(limit))%")
                            .font(.body.monospacedDigit().bold())
                            .frame(width: 45, alignment: .trailing)
                    }

                    HStack {
                        Spacer()
                        Button(role: .destructive) {
                            deleteEntry()
                        } label: {
                            Text("Delete")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.red)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 6)
                                .background(Color.red.opacity(0.15))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                .background(Color.white.opacity(0.05))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.1), lineWidth: 1)
        )
        .onAppear {
            let today = Calendar.current.startOfDay(for: Date())
            time = today.addingTimeInterval(entry.timeSinceMidnight)
            limit = max(minLimit, Double(entry.chargeLevel))
        }
        .onChange(of: time) { updateEntry() }
        .onChange(of: limit) { updateEntry() }
    }

    private func formattedTime(_ interval: TimeInterval) -> String {
        let today = Calendar.current.startOfDay(for: Date())
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: today.addingTimeInterval(interval))
    }

    private func updateEntry() {
        guard let idx = manualSchedule[weekday]?.firstIndex(where: { $0.id == entry.id }) else { return }
        let start = Calendar.current.startOfDay(for: time)
        manualSchedule[weekday]?[idx].timeSinceMidnight = time.timeIntervalSince(start)
        manualSchedule[weekday]?[idx].chargeLevel = Int(limit)
    }

    private func deleteEntry() {
        manualSchedule[weekday]?.removeAll(where: { $0.id == entry.id })
        if manualSchedule[weekday]?.isEmpty == true {
            manualSchedule.removeValue(forKey: weekday)
        }
    }
}
