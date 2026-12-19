import SwiftUI
import Charts

private let tileColumns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

// MARK: - Diagnostics ----------------------------------------------------------------------

struct DiagSection: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let code: String
    let data: [DiagMonth]
    let tests: [DiagTest]
    let england: [DiagMonth]
    let benchmarks: [String: Benchmark]

    var body: some View {
        let latest = data.last!
        let prev = data.dropLast().last
        let eng = england.first { $0.month == latest.month }

        SectionHeader(area: .diag, month: latest.month)
        MetricCard(metric: .diagPct6, orgCode: code, value: latest.pct6, england: eng?.pct6,
                   trend: trend(data, england, month: \.month, value: \.pct6),
                   benchmark: benchmarks[Metric.diagPct6.rawValue])
        LazyVGrid(columns: tileColumns, spacing: 10) {
            StatTile(metric: .diagWaiting, value: latest.waiting, previous: prev?.waiting)
            StatTile(metric: .diagOver6, value: latest.over6, previous: prev?.over6)
            StatTile(metric: .diagActivity, value: latest.activity, previous: prev?.activity)
        }
        if !tests.isEmpty {
            Card {
                Text(mode == .simple ? "Which tests people wait longest for" : "6+ week waits by test")
                    .font(.headline)
                Text(mode == .simple ? "The bar shows the share of people waiting over 6 weeks. Lower is better."
                     : "Share of each test's waiting list at 6+ weeks. Lower is better.")
                    .font(.footnote).foregroundStyle(.secondary)
                ForEach(tests.prefix(8)) { t in
                    ShareRow(label: t.test,
                             detail: "\(t.waiting.formatted()) waiting",
                             share: t.pct6 ?? 0, reference: nil, color: Theme.blue)
                }
            }
        }
    }
}

// MARK: - Trust workforce ------------------------------------------------------------------

struct WorkforceSection: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let series: [WorkforceMonth]
    let latest: WorkforceLatest
    let england: WorkforceLatest?
    let orgType: String?

    var body: some View {
        let prev = series.dropLast().last
        let yearAgo = series.count >= 13 ? series[series.count - 13] : nil

        SectionHeader(area: .workforce, month: latest.month)
        LazyVGrid(columns: tileColumns, spacing: 10) {
            StatTile(metric: .wfHeadcount, value: latest.headcount, previous: prev?.headcount)
            StatTile(metric: .wfFte, value: Int(latest.fte.rounded()), previous: prev.map { Int($0.fte.rounded()) })
        }
        if let yearAgo, yearAgo.fte > 0 {
            let change = (latest.fte - yearAgo.fte) / yearAgo.fte
            Card(padding: 14) {
                Label(mode == .simple
                      ? "\(change >= 0 ? "Up" : "Down") \(abs(change).formatted(.percent.precision(.fractionLength(1)))) on a year ago (full-time equivalent)."
                      : "FTE \(change.formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always()))) year on year (\(MonthFormat.label(yearAgo.month)) to \(MonthFormat.label(latest.month))).",
                      systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        if !latest.groups.isEmpty {
            Card {
                Text(mode == .simple ? "Who works here" : "Staff mix (FTE)").font(.headline)
                Text(mode == .simple
                     ? "Each bar is that group's share of all staff. The grey mark is the share across the whole NHS in England, for comparison."
                     : "Share of total FTE by staff group; grey tick = England. Doctors, nurses, midwives, ambulance and ST&T staff are professionally qualified clinical staff.")
                    .font(.footnote).foregroundStyle(.secondary)
                ForEach(latest.groups) { g in
                    let share = latest.fte > 0 ? g.fte / latest.fte : 0
                    let englandShare = england.flatMap { e -> Double? in
                        guard let eg = e.groups.first(where: { $0.group == g.group }), e.fte > 0 else { return nil }
                        return eg.fte / e.fte
                    }
                    ShareRow(label: StaffGroup.title(g.group, mode),
                             detail: "\(Int(g.fte.rounded()).formatted()) FTE",
                             share: share, reference: englandShare, color: Theme.blue)
                }
                if let orgType {
                    Text(mode == .simple ? "Type of organisation: \(orgType.lowercased())" : "Cluster group: \(orgType)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        if series.count > 1 {
            Card {
                Text(mode == .simple ? "Staff over time" : "FTE trend").font(.headline)
                TrendChart(metric: .wfFte, points: trend(series, [], month: \.month, value: { $0.fte }))
            }
        }
    }
}

// MARK: - GP practice ---------------------------------------------------------------------

struct GPPatientsSection: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let gp: GPStats

    var body: some View {
        let total = gp.patientsLatest ?? gp.patients
        let ageTotal = max(1, gp.ages.reduce(0) { $0 + $1.patients })
        let over65 = gp.ages.filter { ["65TO74", "75TO84", "85PLUS"].contains($0.band) }.reduce(0) { $0 + $1.patients }

        SectionHeader(area: .gpPatients, month: gp.patientsMonth ?? gp.month)
        LazyVGrid(columns: tileColumns, spacing: 10) {
            StatTile(metric: .gpPatients, value: total, previous: nil)
            VStack(alignment: .leading, spacing: 6) {
                Text(mode == .simple ? "Aged 65 or over" : "Patients 65+").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
                Text((Double(over65) / Double(ageTotal)).formatted(.percent.precision(.fractionLength(0))))
                    .font(.title2.bold().monospacedDigit())
                Text("\(over65.formatted()) people").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Theme.paleBlue.opacity(0.6), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        Card {
            Text(mode == .simple ? "Ages of patients" : "Registered population by age").font(.headline)
            Chart(gp.ages) { a in
                BarMark(x: .value("Age", a.label), y: .value("Patients", a.patients), width: .ratio(0.7))
                    .foregroundStyle(Theme.blue)
                    .cornerRadius(4)
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine()
                    AxisValueLabel { Text((v.as(Int.self) ?? 0).formatted(.number.notation(.compactName))) }
                }
            }
            .frame(height: 170)
            Text("\(gp.female.formatted()) female, \(gp.male.formatted()) male. Ages from \(MonthFormat.label(gp.month)).")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct GPStaffSection: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let code: String
    let gp: GPStats
    let benchmarks: [String: Benchmark]

    var body: some View {
        let bench = benchmarks[Metric.gpPatientsPerGp.rawValue]
        SectionHeader(area: .gpStaff, month: gp.month)
        MetricCard(metric: .gpPatientsPerGp, orgCode: code, value: gp.patientsPerGp, england: bench?.england,
                   trend: [], benchmark: bench)
        if gp.gpDataComplete == false {
            Card(padding: 14) {
                Label(mode == .simple ? "Some of this practice\u{2019}s GP numbers were estimated by NHS Digital because the practice didn\u{2019}t send complete data."
                      : "GP figures partly or fully estimated (GP_SOURCE not \u{201C}Fully provided\u{201D}); excluded from the ranking.",
                      systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        Card {
            Text(mode == .simple ? "Who works here" : "Staff in post").font(.headline)
            staffRow(mode == .simple ? "GPs" : "GPs (incl. trainees and locums)", gp.gpHeadcount, gp.gpFte, "stethoscope")
            staffRow(mode == .simple ? "Nurses" : "Nurses", gp.nurseHeadcount, gp.nurseFte, "cross.case")
            staffRow(mode == .simple ? "Pharmacists, physios, paramedics and other care staff" : "Direct patient care (DPC)",
                     gp.dpcHeadcount, gp.dpcFte, "pills")
            staffRow(mode == .simple ? "Receptionists, managers and admin" : "Admin / non-clinical", gp.adminHeadcount, gp.adminFte, "person.text.rectangle")
            Text(mode == .simple ? "\u{201C}Full-time\u{201D} counts two half-time staff as one."
                 : "FTE = 37.5 hours a week. Source: NHS Digital General Practice Workforce, practice level.")
                .font(.caption).foregroundStyle(.secondary)
            if let pcn = gp.pcn {
                Text(mode == .simple ? "Works with nearby practices in \(pcn.capitalized)" : "Primary care network: \(pcn)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func staffRow(_ label: String, _ hc: Int, _ fte: Double, _ icon: String) -> some View {
        HStack {
            Label(label, systemImage: icon).font(.subheadline)
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(hc.formatted()) people").font(.subheadline.weight(.semibold).monospacedDigit())
                Text("\(fte.formatted(.number.precision(.fractionLength(1)))) full-time")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Shared row -----------------------------------------------------------------------

/// A label, a 0–100% bar and an optional grey reference tick (e.g. England).
struct ShareRow: View {
    let label: String
    let detail: String
    let share: Double
    let reference: Double?
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(label).font(.subheadline)
                Spacer()
                Text(share.formatted(.percent.precision(.fractionLength(0)))).font(.subheadline.weight(.semibold).monospacedDigit())
            }
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.paleBlue)
                    Capsule().fill(color).frame(width: max(4, w * min(max(share, 0), 1)))
                    if let reference {
                        Rectangle().fill(Theme.englandInk).frame(width: 2, height: 14).offset(x: w * min(reference, 1) - 1)
                    }
                }
            }
            .frame(height: 8)
            Text(detail + (reference.map { " · England \($0.formatted(.percent.precision(.fractionLength(0))))" } ?? ""))
                .font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(share.formatted(.percent.precision(.fractionLength(0)))). \(detail)"
                            + (reference.map { ", England \($0.formatted(.percent.precision(.fractionLength(0))))" } ?? ""))
    }
}
