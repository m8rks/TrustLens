import SwiftUI
import Charts

// MARK: - Shared pieces --------------------------------------------------------

struct TrendPoint: Identifiable {
    let month: String
    let series: String
    let value: Double
    var id: String { month + series }
    var date: Date { MonthFormat.date(month) }
}

/// Trust vs England line chart with a dashed target line, for percentages.
struct PercentTrendChart: View {
    let points: [TrendPoint]
    let target: Double?

    var body: some View {
        Chart {
            ForEach(points) { p in
                LineMark(x: .value("Month", p.date, unit: .month), y: .value("Percent", p.value))
                    .foregroundStyle(by: .value("Series", p.series))
                    .interpolationMethod(.monotone)
                PointMark(x: .value("Month", p.date, unit: .month), y: .value("Percent", p.value))
                    .foregroundStyle(by: .value("Series", p.series))
                    .symbolSize(14)
            }
            if let target {
                RuleMark(y: .value("Target", target))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(.secondary)
                    .annotation(position: .top, alignment: .leading) {
                        Text("Target \(target.formatted(.percent.precision(.fractionLength(0))))")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
            }
        }
        .chartForegroundStyleScale(["This organisation": Color.accentColor, "England": Color.gray])
        .chartYAxis { AxisMarks(format: .percent.precision(.fractionLength(0))) }
        .chartYScale(domain: yDomain)
        .chartXAxis { AxisMarks(values: .stride(by: .month, count: 3)) { _ in
            AxisGridLine()
            AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits))
        } }
        .frame(height: 180)
    }

    private var yDomain: ClosedRange<Double> {
        let values = points.map(\.value) + [target].compactMap { $0 }
        let lo = max(0, (values.min() ?? 0) - 0.05)
        let hi = min(1, (values.max() ?? 1) + 0.05)
        return lo...max(hi, lo + 0.1)
    }
}

/// One headline number with its comparison to England and the target.
struct MetricRow: View {
    let title: String
    let value: String
    var england: String?
    var status: Status = .neutral

    enum Status { case meets, misses, neutral }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline)
                if let england {
                    Text("England \(england)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            HStack(spacing: 4) {
                switch status {
                case .meets: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    .accessibilityLabel("Meets target")
                case .misses: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .accessibilityLabel("Below target")
                case .neutral: EmptyView()
                }
                Text(value).font(.title3.monospacedDigit().bold())
            }
        }
    }
}

func pct(_ v: Double?) -> String {
    guard let v else { return "–" }
    return v.formatted(.percent.precision(.fractionLength(1)))
}

func count(_ v: Int) -> String { v.formatted(.number) }

func status(_ v: Double?, target: Double) -> MetricRow.Status {
    guard let v else { return .neutral }
    return v >= target ? .meets : .misses
}

private func trend<T>(_ mine: [T], _ england: [T], month: (T) -> String, value: (T) -> Double?) -> [TrendPoint] {
    let months = Set(mine.map(month))
    let a = mine.compactMap { m in value(m).map { TrendPoint(month: month(m), series: "This organisation", value: $0) } }
    let b = england.filter { months.contains(month($0)) }
        .compactMap { m in value(m).map { TrendPoint(month: month(m), series: "England", value: $0) } }
    return a + b
}

// MARK: - A&E ---------------------------------------------------------------------

struct AESection: View {
    let data: [AEMonth]
    let england: [AEMonth]

    var body: some View {
        let latest = data.last!
        let eng = england.first { $0.month == latest.month }
        Section {
            MetricRow(title: "Seen within 4 hours (all A&E types)", value: pct(latest.pct4h),
                      england: eng.map { pct($0.pct4h) }, status: status(latest.pct4h, target: Targets.ae4h))
            if latest.type1Attendances > 0 {
                MetricRow(title: "Seen within 4 hours (major A&E, type 1)", value: pct(latest.type1Pct4h),
                          england: eng.map { pct($0.type1Pct4h) })
            }
            MetricRow(title: "Attendances", value: count(latest.attendances))
            MetricRow(title: "Waited 12+ hours from decision to admit", value: count(latest.dta12h))
            MetricRow(title: "Emergency admissions", value: count(latest.emergencyAdmissions))
            PercentTrendChart(points: trend(data, england, month: \.month, value: \.pct4h), target: Targets.ae4h)
                .padding(.vertical, 4)
        } header: {
            Text("A&E · \(MonthFormat.label(latest.month))")
        } footer: {
            Text("Target: \(Targets.ae4h.formatted(.percent)) of patients admitted, transferred or discharged within 4 hours by March 2027.")
        }
    }
}

// MARK: - Referral to treatment -----------------------------------------------------

struct RTTSection: View {
    let data: [RTTMonth]
    let england: [RTTMonth]

    var body: some View {
        let latest = data.last!
        let eng = england.first { $0.month == latest.month }
        Section {
            MetricRow(title: "Waiting under 18 weeks", value: pct(latest.pct18),
                      england: eng.map { pct($0.pct18) }, status: status(latest.pct18, target: Targets.rtt18))
            MetricRow(title: "Waiting list (pathways)", value: count(latest.waiting))
            MetricRow(title: "Waiting over 52 weeks", value: count(latest.over52))
            MetricRow(title: "Waiting over 65 weeks", value: count(latest.over65))
            PercentTrendChart(points: trend(data, england, month: \.month, value: \.pct18), target: Targets.rtt18)
                .padding(.vertical, 4)
            if data.count > 1 {
                Chart(data) { m in
                    BarMark(x: .value("Month", MonthFormat.date(m.month), unit: .month),
                            y: .value("Waiting", m.waiting))
                        .foregroundStyle(Color.accentColor.opacity(0.7))
                }
                .chartXAxis { AxisMarks(values: .stride(by: .month, count: 3)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits))
                } }
                .frame(height: 140)
                .accessibilityLabel("Waiting list size by month")
            }
        } header: {
            Text("Planned care waiting list · \(MonthFormat.label(latest.month))")
        } footer: {
            Text("Consultant-led referral to treatment, incomplete pathways, all specialties. National target \(Targets.rtt18.formatted(.percent)) within 18 weeks by March 2027.")
        }
    }
}

// MARK: - Cancer ----------------------------------------------------------------------

struct CancerSection: View {
    let data: [CancerMonth]
    let england: [CancerMonth]

    var body: some View {
        let latest = data.last!
        let eng = england.first { $0.month == latest.month }
        Section {
            MetricRow(title: "Diagnosis within 28 days", value: pct(latest.fds?.pct),
                      england: eng.map { pct($0.fds?.pct) }, status: status(latest.fds?.pct, target: Targets.cancerFDS))
            MetricRow(title: "Treated within 62 days of referral", value: pct(latest.d62?.pct),
                      england: eng.map { pct($0.d62?.pct) }, status: status(latest.d62?.pct, target: Targets.cancer62))
            MetricRow(title: "Treated within 31 days of decision", value: pct(latest.d31?.pct),
                      england: eng.map { pct($0.d31?.pct) }, status: status(latest.d31?.pct, target: Targets.cancer31))
            PercentTrendChart(points: trend(data, england, month: \.month, value: { $0.d62?.pct }), target: Targets.cancer62)
                .padding(.vertical, 4)
        } header: {
            Text("Cancer · \(MonthFormat.label(latest.month))\(latest.provisional == true ? " (provisional)" : "")")
        } footer: {
            Text("Chart shows the 62-day standard. Targets for March 2027: 80% within 28 days, 80% within 62 days, 94% within 31 days. Small trusts can swing a lot month to month.")
        }
    }
}
