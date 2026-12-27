import SwiftUI
import Charts
import AppKit
import UniformTypeIdentifiers
import GlideCore

struct HistoryView: View {
    @EnvironmentObject var model: BatteryModel

    @AppStorage("historyTimeRange") private var timeRange: TimeRange = .sixMonths
    @AppStorage("shortHistoryTimeRange") private var shortTimeRange: ShortTimeRange = .sixHours
    @AppStorage("temperatureUnit") private var temperatureUnit: String = "C"
    @State private var importMessage: String?
    @State private var sessionMetric: SessionMetric = .watts

    enum SessionMetric: String, CaseIterable {
        case watts = "Watts"
        case temp = "Temp"
    }

    enum ShortTimeRange: String, CaseIterable {
        case twoHours = "2H"
        case sixHours = "6H"
        case twelveHours = "12H"

        var hours: Int {
            switch self {
            case .twoHours: return 2
            case .sixHours: return 6
            case .twelveHours: return 12
            }
        }
    }

    private var filteredShortTermEntries: [ShortTermBatteryEntry] {
        let entries = model.shortTermHistory
        let cutoff = Calendar.current.date(byAdding: .hour, value: -shortTimeRange.hours, to: Date()) ?? Date()
        return entries.filter { $0.date >= cutoff }
    }


    enum TimeRange: String, CaseIterable {
        case oneMonth = "1M"
        case sixMonths = "6M"
        case oneYear = "1Y"
        case all = "All"

        var days: Int? {
            switch self {
            case .oneMonth: return 30
            case .sixMonths: return 180
            case .oneYear: return 365
            case .all: return nil
            }
        }
    }

    private var filteredEntries: [BatteryHistoryEntry] {
        let entries = model.history
        guard let days = timeRange.days else { return entries }
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        return entries.filter { $0.date >= cutoff }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Time range picker

                HStack {
                    Spacer()
                    shortTimeRangePicker
                    Spacer()
                }
                
                shortTermChart

                chargingSessionCard
                
                Divider().background(Color.white.opacity(0.1))
                
                HStack {
                    Spacer()
                    timeRangePicker
                    Spacer()
                }

                healthChart
                rawCapacitySection
                insightsSection
                cycleChart

                HStack(spacing: 8) {
                    Button {
                        importHistoryCSV()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "square.and.arrow.down")
                                .font(.caption.weight(.semibold))
                            Text("Import CSV")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.05))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)

                    if !model.history.isEmpty {
                        Button {
                            exportHistoryCSV()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.caption.weight(.semibold))
                                Text("Export CSV")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color.white.opacity(0.05))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let msg = importMessage {
                    Text(msg)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(GlideTheme.signalGreen)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
    }


    // MARK: - Short Time Range Picker

    private var shortTimeRangePicker: some View {
        HStack(spacing: 4) {
            ForEach(ShortTimeRange.allCases, id: \.rawValue) { range in
                Button {
                    shortTimeRange = range
                } label: {
                    Text(range.rawValue)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(shortTimeRange == range ? Color.white.opacity(0.15) : Color.clear)
                        )
                        .overlay(
                            Capsule()
                                .stroke(shortTimeRange == range ? Color.white.opacity(0.2) : Color.clear, lineWidth: 0.5)
                        )
                        .foregroundStyle(shortTimeRange == range ? .primary : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.white.opacity(0.04))
        .clipShape(Capsule())
    }

    // MARK: - Short Term Chart
    
    private var shortTermChart: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Label("Battery Level", systemImage: "bolt.batteryblock.fill")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let latest = filteredShortTermEntries.last?.percent {
                    Text("\(latest)%")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(GlideTheme.signalGreen)
                }
            }

            if filteredShortTermEntries.isEmpty {
                VStack {
                    Spacer()
                    Text("Gathering Data...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(height: 140)
                .frame(maxWidth: .infinity)
                .glassCard()
            } else {
                IsolatedShortTermChart(entries: filteredShortTermEntries, rangeHours: shortTimeRange.hours)
                .equatable()
                .frame(height: 140)
                .glassCard()
            }
        }
    }

    // MARK: - Live Charging Session Card

    private var activeOrLatestSession: ChargingSession? {
        model.currentSession ?? model.recentSessions.first
    }

    private func displayTemp(_ c: Double) -> Double {
        temperatureUnit == "F" ? c * 9.0 / 5.0 + 32.0 : c
    }

    private var chargingSessionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                HStack(spacing: 6) {
                    Label("Charging Session", systemImage: "waveform.path.ecg")
                        .font(.subheadline.weight(.semibold))
                    if model.currentSession != nil {
                        Text("LIVE")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(GlideTheme.signalGreen)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(GlideTheme.signalGreen.opacity(0.15))
                            .clipShape(Capsule())
                    }
                }
                Spacer()
                HStack(spacing: 2) {
                    ForEach(SessionMetric.allCases, id: \.rawValue) { metric in
                        Button {
                            sessionMetric = metric
                        } label: {
                            Text(metric.rawValue)
                                .font(.system(size: 10, weight: .semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule()
                                        .fill(sessionMetric == metric ? Color.white.opacity(0.15) : Color.clear)
                                )
                                .foregroundStyle(sessionMetric == metric ? .primary : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(Color.white.opacity(0.05))
                .clipShape(Capsule())
            }

            if let session = activeOrLatestSession {
                let peakTempStr = session.peakTempC > 0
                    ? String(format: "%.1f°%@", displayTemp(session.peakTempC), temperatureUnit)
                    : "—"
                let summary = "\(session.startPercent)% → \(session.endPercent)% · \(session.durationMinutes)m · peak \(peakTempStr)"
                Text(summary)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                if session.points.count >= 2 {
                    let accent = sessionMetric == .watts ? GlideTheme.signalGreen : GlideTheme.orange
                    Chart(session.points) { point in
                        let value = sessionMetric == .watts
                            ? point.watts
                            : displayTemp(point.tempC ?? 0)
                        LineMark(
                            x: .value("Time", point.date),
                            y: .value(sessionMetric.rawValue, value)
                        )
                        .foregroundStyle(accent)
                        .lineStyle(StrokeStyle(lineWidth: 2))

                        AreaMark(
                            x: .value("Time", point.date),
                            y: .value(sessionMetric.rawValue, value)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [accent.opacity(0.22), accent.opacity(0.0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                            AxisValueLabel {
                                let v = value.as(Double.self) ?? 0
                                Text(sessionMetric == .watts ? "\(Int(v))W" : "\(Int(v))°")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                            AxisGridLine()
                                .foregroundStyle(Color.white.opacity(0.06))
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .automatic(desiredCount: 3)) { value in
                            AxisValueLabel {
                                if let d = value.as(Date.self) {
                                    Text(d, format: .dateTime.hour().minute())
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .frame(height: 110)
                } else {
                    Text("Collecting samples…")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, minHeight: 54)
                }

                if !model.recentSessions.isEmpty {
                    insightDivider
                    VStack(spacing: 4) {
                        ForEach(model.recentSessions.prefix(4)) { entry in
                            HStack(spacing: 6) {
                                Text(entry.startedAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                Spacer()
                                Text("\(entry.startPercent)% → \(entry.endPercent)%")
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                                Text("· \(entry.durationMinutes)m")
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                Text(String(format: "· %.0fW", entry.peakWatts))
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(GlideTheme.signalGreen)
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        Button {
                            exportSessionsCSV()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.caption2.weight(.semibold))
                                Text("Export CSV")
                                    .font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.05))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            confirmClearSessions()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "trash")
                                    .font(.caption2.weight(.semibold))
                                Text("Clear")
                                    .font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(GlideTheme.signalRed.opacity(0.9))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(GlideTheme.signalRed.opacity(0.10))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
            } else {
                VStack(spacing: 4) {
                    Text("No charging sessions recorded yet")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("Plug in to record live wattage and temperature curves.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
        }
        .glassCard()
    }

    // MARK: - Time Range Picker

    private var timeRangePicker: some View {
        HStack(spacing: 4) {
            ForEach(TimeRange.allCases, id: \.rawValue) { range in
                Button {
                    timeRange = range
                } label: {
                    Text(range.rawValue)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(timeRange == range ? Color.white.opacity(0.15) : Color.clear)
                        )
                        .overlay(
                            Capsule()
                                .stroke(timeRange == range ? Color.white.opacity(0.2) : Color.clear, lineWidth: 0.5)
                        )
                        .foregroundStyle(timeRange == range ? .primary : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.white.opacity(0.04))
        .clipShape(Capsule())
    }

    // MARK: - Health Chart

    private var healthChart: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Label("Battery Health", systemImage: "heart.fill")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let latest = filteredEntries.last?.healthPercent {
                    Text("\(latest)%")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(GlideTheme.pink)
                }
            }

            if filteredEntries.isEmpty {
                emptyState
            } else {
                Chart(filteredEntries) { entry in
                    LineMark(
                        x: .value("Date", entry.date),
                        y: .value("Health", entry.healthPercent)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [GlideTheme.pink.opacity(0.8), GlideTheme.pink],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .lineStyle(StrokeStyle(lineWidth: 2.5))

                    if filteredEntries.count == 1 {
                        PointMark(
                            x: .value("Date", entry.date),
                            y: .value("Health", entry.healthPercent)
                        )
                        .foregroundStyle(GlideTheme.pink)
                    }

                    AreaMark(
                        x: .value("Date", entry.date),
                        yStart: .value("Min", 70),
                        yEnd: .value("Health", entry.healthPercent)
                    )
                    
                    .foregroundStyle(
                        LinearGradient(
                            colors: [GlideTheme.pink.opacity(0.2), GlideTheme.pink.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                .chartYScale(domain: 70...100)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: [75, 85, 95]) { value in
                        AxisValueLabel {
                            Text("\(value.as(Int.self) ?? 0)%")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        AxisGridLine()
                            .foregroundStyle(Color.white.opacity(0.06))
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            .font(.system(size: 9))
                            .foregroundStyle(.white)
                        AxisGridLine()
                            .foregroundStyle(Color.white.opacity(0.06))
                    }
                }
                .frame(height: 140)
            }
        }
        .glassCard()
    }

    private var rawCapacitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Spacer()
                
                VStack(spacing: 4) {
                    Text("Current Max")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.tertiary)
                    if let maxCap = model.snapshot?.raw["AppleRawMaxCapacity"] as? Int ?? model.snapshot?.raw["BatteryData.FullChargeCapacity"] as? Int {
                        Text("\(maxCap) mAh")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(GlideTheme.pink)
                    } else {
                        Text("--")
                            .font(.title3.weight(.bold))
                    }
                }
                
                Spacer()
                Spacer()
                
                VStack(spacing: 4) {
                    Text("Design Capacity")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.tertiary)
                    if let design = model.snapshot?.raw["DesignCapacity"] as? Int ?? model.snapshot?.raw["BatteryData.DesignCapacity"] as? Int {
                        Text("\(design) mAh")
                            .font(.title2.weight(.bold))
                    } else {
                        Text("--")
                            .font(.title3.weight(.bold))
                    }
                }
                
                Spacer()
            }
            .padding(.vertical, 4)
        }
        .padding(14)
        .background(Color.white.opacity(0.02))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.05), lineWidth: 1))
    }

    private var insightsSection: some View {
        let entries = filteredEntries.sorted { $0.date < $1.date }
        let spanDays: Double = {
            guard let first = entries.first, let last = entries.last else { return 0 }
            return max(0, last.date.timeIntervalSince(first.date) / 86400.0)
        }()

        let capacityDeltaText: String = {
            guard let first = entries.first?.maxCapacity,
                  let last = entries.last?.maxCapacity,
                  entries.count >= 2 else { return "Needs 2+ days" }
            let delta = last - first
            if delta == 0 { return "Steady" }
            return delta > 0 ? "+\(delta) mAh" : "−\(abs(delta)) mAh"
        }()

        let cyclePaceText: String = {
            guard let first = entries.first,
                  let last = entries.last,
                  spanDays >= 7 else { return "Needs 7+ days" }
            let deltaCycles = max(0, last.cycleCount - first.cycleCount)
            let perYear = Int((Double(deltaCycles) / spanDays * 365.0).rounded())
            return "~\(perYear) / yr"
        }()

        let projectionText: String = {
            let currentHealth = model.snapshot?.healthPercent ?? entries.last?.healthPercent ?? 0
            guard currentHealth > 0 else { return "—" }
            if currentHealth <= 80 { return "At/below 80%" }
            guard let first = entries.first,
                  let last = entries.last,
                  spanDays >= 14 else { return "Needs 14+ days" }
            let loss = first.healthPercent - last.healthPercent
            guard loss > 0 else { return "Holding steady" }
            let lossPerMonth = (Double(loss) / spanDays) * 30.0
            let monthsLeft = Int((Double(currentHealth - 80) / lossPerMonth).rounded())
            if monthsLeft >= 24 {
                return "~\(monthsLeft / 12)y \(monthsLeft % 12)m"
            }
            return "~\(max(1, monthsLeft)) mo"
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Health Insights", systemImage: "sparkles")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(timeRange.rawValue)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            VStack(spacing: 0) {
                insightRow(label: "Capacity Trend", value: capacityDeltaText, color: GlideTheme.pink)
                insightDivider
                insightRow(label: "Cycle Pace", value: cyclePaceText, color: GlideTheme.teal)
                insightDivider
                insightRow(label: "Est. to 80%", value: projectionText, color: GlideTheme.signalGreen)
            }
        }
        .glassCard()
    }

    private func insightRow(label: String, value: String, color: Color) -> some View {
        HStack {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Text(value)
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, 7)
    }

    private var insightDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.06))
            .frame(height: 0.5)
    }

    // MARK: - Cycle Chart

    private var cycleChart: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Label("Cycle Count", systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let latest = filteredEntries.last?.cycleCount {
                    Text("\(latest)")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(GlideTheme.teal)
                }
            }

            if filteredEntries.isEmpty {
                emptyState
            } else {
                Chart(filteredEntries) { entry in
                    LineMark(
                        x: .value("Date", entry.date),
                        y: .value("Cycles", entry.cycleCount)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: [GlideTheme.teal.opacity(0.8), GlideTheme.teal],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .lineStyle(StrokeStyle(lineWidth: 2.5))

                    if filteredEntries.count == 1 {
                        PointMark(
                            x: .value("Date", entry.date),
                            y: .value("Cycles", entry.cycleCount)
                        )
                        .foregroundStyle(GlideTheme.teal)
                    }

                    AreaMark(
                        x: .value("Date", entry.date),
                        y: .value("Cycles", entry.cycleCount)
                    )
                    
                    .foregroundStyle(
                        LinearGradient(
                            colors: [GlideTheme.teal.opacity(0.2), GlideTheme.teal.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                        AxisValueLabel {
                            Text("\(value.as(Int.self) ?? 0)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        AxisGridLine()
                            .foregroundStyle(Color.white.opacity(0.06))
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            .font(.system(size: 9))
                            .foregroundStyle(.white)
                        AxisGridLine()
                            .foregroundStyle(Color.white.opacity(0.06))
                    }
                }
                .frame(height: 140)
            }
        }
        .glassCard()
    }

    private func importHistoryCSV() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK, let url = panel.url,
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return }

            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let isoPlain = ISO8601DateFormatter()

            var parsed: [BatteryHistoryEntry] = []
            for rawLine in text.split(whereSeparator: \.isNewline) {
                let cols = rawLine.split(separator: ",", omittingEmptySubsequences: false).map {
                    String($0).trimmingCharacters(in: .whitespaces)
                }
                guard cols.count >= 3,
                      cols[0].lowercased() != "date",
                      let date = isoFrac.date(from: cols[0]) ?? isoPlain.date(from: cols[0]),
                      let health = Int(cols[1]),
                      let cycles = Int(cols[2]) else { continue }
                let maxCap = cols.count > 3 ? Int(cols[3]) : nil
                let designCap = cols.count > 4 ? Int(cols[4]) : nil
                parsed.append(BatteryHistoryEntry(
                    date: date,
                    healthPercent: health,
                    cycleCount: cycles,
                    maxCapacity: maxCap,
                    designCapacity: designCap
                ))
            }

            let count = model.importHistory(entries: parsed)
            importMessage = count > 0 ? "Imported \(count) day\(count == 1 ? "" : "s") of history." : "No valid rows found in CSV."
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                importMessage = nil
            }
        }
    }

    private func exportHistoryCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Glide-Battery-History.csv"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let iso = ISO8601DateFormatter()
            var lines = ["date,health_percent,cycle_count,max_capacity_mah,design_capacity_mah"]
            for entry in model.history.sorted(by: { $0.date < $1.date }) {
                let maxCap = entry.maxCapacity.map(String.init) ?? ""
                let designCap = entry.designCapacity.map(String.init) ?? ""
                lines.append("\(iso.string(from: entry.date)),\(entry.healthPercent),\(entry.cycleCount),\(maxCap),\(designCap)")
            }
            try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func exportSessionsCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Glide-Charging-Sessions.csv"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let iso = ISO8601DateFormatter()
            var lines = ["started_at,ended_at,start_percent,end_percent,duration_minutes,peak_watts,peak_temp_c,samples"]
            for s in model.recentSessions {
                let endStr = s.endedAt.map { iso.string(from: $0) } ?? ""
                let tempStr = s.peakTempC > 0 ? String(format: "%.1f", s.peakTempC) : ""
                lines.append("\(iso.string(from: s.startedAt)),\(endStr),\(s.startPercent),\(s.endPercent),\(s.durationMinutes),\(String(format: "%.1f", s.peakWatts)),\(tempStr),\(s.points.count)")
            }
            try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func confirmClearSessions() {
        let alert = NSAlert()
        alert.messageText = "Clear Charging Sessions?"
        alert.informativeText = "This removes your saved charging session log. Your daily battery health history will not be affected."
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        if alert.runModal() == .alertFirstButtonReturn {
            model.clearSessions()
        }
    }

    // MARK: - Empty State

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .font(.title2)
                .foregroundStyle(.tertiary)
            Text("Not enough data yet")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Text("Glide logs once per day")
                .font(.caption2)
                .foregroundStyle(.quaternary)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 120)
    }
}


struct IsolatedShortTermChart: View, Equatable {
    let entries: [ShortTermBatteryEntry]
    let rangeHours: Int

    static func == (lhs: IsolatedShortTermChart, rhs: IsolatedShortTermChart) -> Bool {
        return lhs.entries.count == rhs.entries.count &&
               lhs.rangeHours == rhs.rangeHours &&
               lhs.entries.last?.date == rhs.entries.last?.date
    }

    var body: some View {
        let now = Date()
        let startDate = Calendar.current.date(byAdding: .hour, value: -rangeHours, to: now) ?? now

        Chart(entries) { entry in
            LineMark(
                x: .value("Time", entry.date),
                y: .value("Level", entry.percent)
            )
            .foregroundStyle(GlideTheme.signalGreen)
            .lineStyle(StrokeStyle(lineWidth: 2.5))

            AreaMark(
                x: .value("Time", entry.date),
                y: .value("Level", entry.percent)
            )
            .foregroundStyle(
                LinearGradient(
                    colors: [GlideTheme.signalGreen.opacity(0.2), GlideTheme.signalGreen.opacity(0.0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .chartXScale(domain: startDate...now)
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0, 50, 100]) { value in
                AxisValueLabel {
                    Text("\(value.as(Int.self) ?? 0)%")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                AxisGridLine()
                    .foregroundStyle(Color.white.opacity(0.06))
            }
        }
        .chartXAxis {
            let strideCount = rangeHours >= 12 ? 2 : 1
            AxisMarks(values: .stride(by: .hour, count: strideCount)) { value in
                AxisValueLabel() {
                    if let date = value.as(Date.self) {
                        Text(date, format: .dateTime.hour())
                            .font(.system(size: 9))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
