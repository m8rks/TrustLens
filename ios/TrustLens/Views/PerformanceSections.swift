import SwiftUI
import Charts

// MARK: - Data helpers ------------------------------------------------------------

struct TrendPoint: Identifiable {
    let month: String
    let series: String
    let value: Double
    var id: String { month + series }
    var date: Date { MonthFormat.date(month) }
}

let thisSeries = "This organisation"
let englandSeries = "England"

func trend<T>(_ mine: [T], _ england: [T], month: (T) -> String, value: (T) -> Double?) -> [TrendPoint] {
    let months = Set(mine.map(month))
    let a = mine.compactMap { m in value(m).map { TrendPoint(month: month(m), series: thisSeries, value: $0) } }
    let b = england.filter { months.contains(month($0)) }
        .compactMap { m in value(m).map { TrendPoint(month: month(m), series: englandSeries, value: $0) } }
    return a + b
}

func ratio(_ num: Int, _ den: Int) -> Double? { den > 0 ? Double(num) / Double(den) : nil }

func ordinal(_ n: Int) -> String {
    let f = NumberFormatter()
    f.numberStyle = .ordinal
    f.locale = Locale(identifier: "en_GB")
    return f.string(from: NSNumber(value: n)) ?? "\(n)"
}

// MARK: - Small labels ----------------------------------------------------------------

/// "Higher is better" / "Lower is better", with an arrow.
struct DirectionLabel: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let metric: Metric
    var body: some View {
        Label(metric.directionText(mode),
              systemImage: metric.higherIsBetter == true ? "arrow.up.circle"
                : metric.higherIsBetter == false ? "arrow.down.circle" : "minus.circle")
            .font(.caption.weight(.medium))
            .foregroundStyle(Theme.midBlue)
    }
}

/// "12th of 121" badge for the card header.
struct RankBadge: View {
    let rank: Int
    let count: Int
    var body: some View {
        Text("\(ordinal(rank)) of \(count)")
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(Theme.blue)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Theme.paleBlue, in: Capsule())
            .accessibilityLabel("Ranked \(ordinal(rank)) of \(count) trusts")
    }
}

// MARK: - Metric card -----------------------------------------------------------------

/// One headline measure: value, target status, rank, England, which direction is good,
/// a plain or technical description, a national scale, and "other trusts" / "over time" charts.
struct MetricCard: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let metric: Metric
    let orgCode: String
    let value: Double?
    let england: Double?
    let trend: [TrendPoint]
    let benchmark: Benchmark?

    /// Charts stay closed until asked for, so a page reads as a list of results.
    @State private var panel: Panel?
    enum Panel: Hashable { case about, ranking, trend }

    var body: some View {
        let rank = benchmark?.rank(of: orgCode)

        Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(metric.title(mode)).font(.headline)
                    DirectionLabel(metric: metric)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 6) {
                    if let target = metric.target, let value { StatusChip(meets: value >= target) }
                    if let rank, let count = benchmark?.values.count { RankBadge(rank: rank, count: count) }
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(metric.format(value))
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.blue)
                if metric.isPer100 { Text("per 100").font(.subheadline).foregroundStyle(.secondary) }
                Spacer()
                if let england {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("England").font(.caption).foregroundStyle(.secondary)
                        Text(metric.format(england)).font(.title3.weight(.semibold).monospacedDigit())
                    }
                }
            }
            if let verdict { Label(verdict.text, systemImage: verdict.icon).font(.subheadline.weight(.medium)).foregroundStyle(verdict.color) }

            if mode == .expert, metric.isPercent && !metric.isPer100, let value {
                NationalScale(value: value, england: england, target: metric.target)
            }

            HStack(spacing: 8) {
                panelButton(.about, mode == .simple ? "What is this?" : "Definition", "info.circle")
                if let benchmark, !benchmark.values.isEmpty {
                    panelButton(.ranking, mode == .simple ? "Compare" : "Ranking", "chart.bar.xaxis")
                }
                if trend.filter({ $0.series == thisSeries }).count > 1 {
                    panelButton(.trend, mode == .simple ? "Over time" : "Trend", "chart.line.uptrend.xyaxis")
                }
            }

            switch panel {
            case .about:
                Text(metric.description(mode))
                    .font(mode == .simple ? .subheadline : .footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            case .ranking:
                if let benchmark { RankChart(metric: metric, orgCode: orgCode, benchmark: benchmark).transition(.opacity) }
            case .trend:
                TrendChart(metric: metric, points: trend).transition(.opacity)
            case nil:
                EmptyView()
            }
        }
    }

    private func panelButton(_ p: Panel, _ title: String, _ icon: String) -> some View {
        let on = panel == p
        return Button {
            withAnimation(.snappy) { panel = on ? nil : p }
        } label: {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(on ? AnyShapeStyle(Theme.blue) : AnyShapeStyle(Theme.paleBlue), in: Capsule())
                .foregroundStyle(on ? Color.white : Theme.deepBlue)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint(on ? "Hides the details" : "Shows the details")
    }

    /// A plain-English comparison with England, using the metric's good direction.
    private var verdict: (text: String, icon: String, color: Color)? {
        guard let value, let england, let higher = metric.higherIsBetter, england != 0 else { return nil }
        let diff = (value - england) / abs(england)
        if abs(diff) < 0.02 {
            return ("About the same as England", "equal.circle", .secondary)
        }
        let better = (diff > 0) == higher
        return better ? ("Better than the England average", "hand.thumbsup.fill", Theme.good)
                      : ("Worse than the England average", "hand.thumbsdown.fill", Theme.warning)
    }
}

// MARK: - National scale (bullet bar) ----------------------------------------------------

/// 0–100% track: blue fill to this organisation's value, with England and the target marked.
struct NationalScale: View {
    let value: Double
    let england: Double?
    let target: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.paleBlue)
                    Capsule().fill(Theme.heroGradient)
                        .frame(width: max(8, w * min(max(value, 0), 1)))
                    if let england { marker(at: w * england, color: Theme.englandInk) }
                    if let target { marker(at: w * target, color: Color.primary) }
                }
            }
            .frame(height: 14)
            HStack(spacing: 14) {
                legend(color: Theme.blue, text: "This organisation")
                if england != nil { legend(color: Theme.englandInk, text: "England") }
                if let target { legend(color: .primary, text: "Target \(target.formatted(.percent))") }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("This organisation \(value.formatted(.percent.precision(.fractionLength(1))))"
            + (england.map { ", England \($0.formatted(.percent.precision(.fractionLength(1))))" } ?? "")
            + (target.map { ", target \($0.formatted(.percent))" } ?? ""))
    }

    private func marker(at x: CGFloat, color: Color) -> some View {
        Rectangle().fill(color).frame(width: 2, height: 22).offset(x: x - 1)
    }

    private func legend(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 10, height: 3)
            Text(text)
        }
    }
}

// MARK: - Rank chart --------------------------------------------------------------------

/// Every trust as a thin bar, best on the left. This organisation is blue; touch to see others.
struct RankChart: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let metric: Metric
    let orgCode: String
    let benchmark: Benchmark
    @State private var selected: Int?

    var body: some View {
        let values = benchmark.values
        let rank = benchmark.rank(of: orgCode)
        let shown: Benchmark.Entry? = selected.flatMap { (1...values.count).contains($0) ? values[$0 - 1] : nil }

        VStack(alignment: .leading, spacing: 8) {
            Text(summary(rank: rank, count: values.count))
                .font(.subheadline.weight(.semibold))
            Chart {
                ForEach(plotted(values), id: \.element.code) { item in
                    BarMark(x: .value("Rank", item.offset + 1), y: .value("Value", item.element.value), width: .ratio(0.7))
                        .foregroundStyle(item.element.code == orgCode ? Theme.blue
                                         : (item.offset + 1 == selected ? Theme.aqua : Theme.peer))
                }
                if let england = benchmark.england {
                    RuleMark(y: .value("England", england))
                        .foregroundStyle(Theme.englandInk)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .annotation(position: .top, alignment: .trailing) {
                            Text("England").font(.caption2).foregroundStyle(.secondary)
                        }
                }
                if let target = metric.target {
                    RuleMark(y: .value("Target", target))
                        .foregroundStyle(Color.primary.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                        .annotation(position: .top, alignment: .leading) {
                            Text("Target").font(.caption2).foregroundStyle(.secondary)
                        }
                }
            }
            .chartXSelection(value: $selected)
            .chartXAxis {
                AxisMarks(values: [1, values.count]) { v in
                    AxisValueLabel {
                        if let i = v.as(Int.self) {
                            Text(i == 1 ? "Best" : "Worst")
                        }
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine()
                    AxisValueLabel { Text(metric.format(v.as(Double.self))) }
                }
            }
            .frame(height: 170)
            .accessibilityLabel("\(values.count) \(peers) ranked from best to worst")

            if let shown {
                HStack {
                    Text("\(ordinal((values.firstIndex { $0.code == shown.code } ?? 0) + 1)). \(shown.name.orgDisplayName)")
                        .lineLimit(1)
                    Spacer()
                    Text(metric.format(shown.value)).monospacedDigit().bold()
                }
                .font(.caption)
                .padding(8)
                .background(Theme.aqua.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            } else {
                Text(footnote).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var peers: String { benchmark.peers ?? "NHS trusts" }

    /// Thousands of GP practices are too many bars to draw: keep an even sample plus this organisation.
    private func plotted(_ values: [Benchmark.Entry]) -> [(offset: Int, element: Benchmark.Entry)] {
        let step = max(1, values.count / 300)
        return values.enumerated()
            .filter { $0.offset % step == 0 || $0.element.code == orgCode }
            .map { (offset: $0.offset, element: $0.element) }
    }

    private var footnote: String {
        let direction = benchmark.higherIsBetter ? "highest" : "lowest"
        let one = peers == "GP practices" ? "GP practice" : "NHS trust"
        let sampled = benchmark.values.count > 300 ? " Only some bars are drawn, but the ranking uses all \(benchmark.values.count)." : ""
        return "Each bar is one \(one) in \(MonthFormat.label(benchmark.month)), ranked with the \(direction) value as best. Touch the chart to see which is which.\(sampled)"
    }

    private func summary(rank: Int?, count: Int) -> String {
        guard let rank else {
            return mode == .simple ? "This organisation isn\u{2019}t in this ranking, usually because it is too small or doesn\u{2019}t run this service."
                : "Not ranked (below volume threshold or not reported this month)."
        }
        let position = Double(rank) / Double(count)
        let band = position <= 0.25 ? "top quarter" : position <= 0.5 ? "second quarter"
            : position <= 0.75 ? "third quarter" : "bottom quarter"
        switch mode {
        case .simple:
            let better = Int((Double(count - rank) / Double(max(count - 1, 1)) * 100).rounded())
            return "\(ordinal(rank)) of \(count) \(peers == "NHS trusts" ? "hospital trusts" : peers): better than \(better)% of them"
        case .expert:
            return "Ranked \(ordinal(rank)) of \(count) \(peers) (\(band))"
        }
    }
}

// MARK: - Trend chart -------------------------------------------------------------------

struct TrendChart: View {
    let metric: Metric
    let points: [TrendPoint]

    var body: some View {
        if points.filter({ $0.series == thisSeries }).count < 2 {
            Text("Not enough months yet to show a trend.").font(.footnote).foregroundStyle(.secondary)
        } else {
            Chart {
                ForEach(points) { p in
                    LineMark(x: .value("Month", p.date, unit: .month), y: .value("Value", p.value))
                        .foregroundStyle(by: .value("Series", p.series))
                        .lineStyle(StrokeStyle(lineWidth: 2))
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Month", p.date, unit: .month), y: .value("Value", p.value))
                        .foregroundStyle(by: .value("Series", p.series))
                        .symbolSize(30)
                }
                if let target = metric.target {
                    RuleMark(y: .value("Target", target))
                        .foregroundStyle(Color.primary.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .annotation(position: .top, alignment: .leading) {
                            Text("Target").font(.caption2).foregroundStyle(.secondary)
                        }
                }
            }
            .chartForegroundStyleScale([thisSeries: Theme.blue, englandSeries: Theme.englandInk])
            .chartLegend(position: .bottom)
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine()
                    AxisValueLabel { Text(metric.format(v.as(Double.self))) }
                }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .month, count: 3)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits))
                }
            }
            .frame(height: 180)
        }
    }
}

// MARK: - Stat tiles for counts ----------------------------------------------------------

struct StatTile: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let metric: Metric
    let value: Int
    let previous: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(metric.title(mode)).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
            Text(value.formatted(.number)).font(.title2.bold().monospacedDigit())
            if let previous, previous > 0 {
                let change = Double(value - previous) / Double(previous)
                let up = change > 0
                let neutral = abs(change) < 0.005 || metric.higherIsBetter == nil
                let good = up == (metric.higherIsBetter ?? true)
                Label("\(change.formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always()))) on last month",
                      systemImage: up ? "arrow.up.right" : "arrow.down.right")
                    .font(.caption2)
                    .foregroundStyle(neutral ? Color.secondary : (good ? Theme.good : Theme.warning))
            }
            Text(metric.higherIsBetter == nil ? "Activity: no good or bad direction" : metric.directionText(mode))
                .font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.paleBlue.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Sections -------------------------------------------------------------------------

struct SectionHeader: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let area: CareArea
    let month: String
    var provisional = false
    var body: some View {
        SectionHeading(title: area.title(mode),
                       subtitle: MonthFormat.label(month) + (provisional ? " · provisional" : ""),
                       systemImage: area.systemImage)
    }
}

private let tileColumns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

struct AESection: View {
    let code: String
    let data: [AEMonth]
    let england: [AEMonth]
    let benchmarks: [String: Benchmark]

    var body: some View {
        let latest = data.last!
        let prev = data.dropLast().last
        let eng = england.first { $0.month == latest.month }
        let rate: (AEMonth) -> Double? = { ratio($0.dta12h, $0.emergencyAdmissions) }

        SectionHeader(area: .ae, month: latest.month)
        MetricCard(metric: .aePct4h, orgCode: code, value: latest.pct4h, england: eng?.pct4h,
                   trend: trend(data, england, month: \.month, value: \.pct4h),
                   benchmark: benchmarks[Metric.aePct4h.rawValue])
        if latest.type1Attendances > 0 {
            MetricCard(metric: .aeType1Pct4h, orgCode: code, value: latest.type1Pct4h, england: eng?.type1Pct4h,
                       trend: trend(data, england, month: \.month, value: \.type1Pct4h),
                       benchmark: benchmarks[Metric.aeType1Pct4h.rawValue])
            MetricCard(metric: .aeDTA12hRate, orgCode: code, value: rate(latest), england: eng.flatMap(rate),
                       trend: trend(data, england, month: \.month, value: rate),
                       benchmark: benchmarks[Metric.aeDTA12hRate.rawValue])
        }
        LazyVGrid(columns: tileColumns, spacing: 10) {
            StatTile(metric: .aeAttendances, value: latest.attendances, previous: prev?.attendances)
            StatTile(metric: .aeDTA12h, value: latest.dta12h, previous: prev?.dta12h)
            StatTile(metric: .aeEmergencyAdmissions, value: latest.emergencyAdmissions, previous: prev?.emergencyAdmissions)
        }
    }
}

struct RTTSection: View {
    let code: String
    let data: [RTTMonth]
    let england: [RTTMonth]
    let benchmarks: [String: Benchmark]

    var body: some View {
        let latest = data.last!
        let prev = data.dropLast().last
        let eng = england.first { $0.month == latest.month }
        let share: (RTTMonth) -> Double? = { ratio($0.over52, $0.waiting) }

        SectionHeader(area: .rtt, month: latest.month)
        MetricCard(metric: .rttPct18, orgCode: code, value: latest.pct18, england: eng?.pct18,
                   trend: trend(data, england, month: \.month, value: \.pct18),
                   benchmark: benchmarks[Metric.rttPct18.rawValue])
        MetricCard(metric: .rttOver52Share, orgCode: code, value: share(latest), england: eng.flatMap(share),
                   trend: trend(data, england, month: \.month, value: share),
                   benchmark: benchmarks[Metric.rttOver52Share.rawValue])
        LazyVGrid(columns: tileColumns, spacing: 10) {
            StatTile(metric: .rttWaiting, value: latest.waiting, previous: prev?.waiting)
            StatTile(metric: .rttOver52, value: latest.over52, previous: prev?.over52)
            StatTile(metric: .rttOver65, value: latest.over65, previous: prev?.over65)
        }
    }
}

struct CancerSection: View {
    let code: String
    let data: [CancerMonth]
    let england: [CancerMonth]
    let benchmarks: [String: Benchmark]

    var body: some View {
        let latest = data.last!
        let eng = england.first { $0.month == latest.month }

        SectionHeader(area: .cancer, month: latest.month, provisional: latest.provisional == true)
        MetricCard(metric: .cancerFDS, orgCode: code, value: latest.fds?.pct, england: eng?.fds?.pct,
                   trend: trend(data, england, month: \.month, value: { $0.fds?.pct }),
                   benchmark: benchmarks[Metric.cancerFDS.rawValue])
        MetricCard(metric: .cancer62, orgCode: code, value: latest.d62?.pct, england: eng?.d62?.pct,
                   trend: trend(data, england, month: \.month, value: { $0.d62?.pct }),
                   benchmark: benchmarks[Metric.cancer62.rawValue])
        MetricCard(metric: .cancer31, orgCode: code, value: latest.d31?.pct, england: eng?.d31?.pct,
                   trend: trend(data, england, month: \.month, value: { $0.d31?.pct }),
                   benchmark: benchmarks[Metric.cancer31.rawValue])
    }
}
