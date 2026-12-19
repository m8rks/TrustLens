import Foundation

/// Plain English ("Simple") or health and care terminology ("Expert").
enum TermMode: String, CaseIterable, Identifiable {
    case simple, expert
    static let storageKey = "terminologyMode"
    var id: String { rawValue }
    var label: String { self == .simple ? "Simple" : "Expert" }
}

/// Every headline measure the app shows, with wording for both modes.
enum Metric: String, CaseIterable {
    case aePct4h = "ae_pct4h"
    case aeType1Pct4h = "ae_type1_pct4h"
    case aeAttendances = "ae_attendances"
    case aeDTA12h = "ae_dta12h"
    case aeDTA12hRate = "ae_dta12h_rate"
    case aeEmergencyAdmissions = "ae_emergency"
    case rttPct18 = "rtt_pct18"
    case rttWaiting = "rtt_waiting"
    case rttOver52 = "rtt_over52"
    case rttOver65 = "rtt_over65"
    case rttOver52Share = "rtt_over52_share"
    case cancerFDS = "cancer_fds"
    case cancer62 = "cancer_d62"
    case cancer31 = "cancer_d31"
    case diagPct6 = "diag_pct6"
    case diagWaiting = "diag_waiting"
    case diagOver6 = "diag_over6"
    case diagActivity = "diag_activity"
    case wfHeadcount = "wf_headcount"
    case wfFte = "wf_fte"
    case gpPatients = "gp_patients"
    case gpPatientsPerGp = "gp_patients_per_gp"

    func title(_ mode: TermMode) -> String {
        switch (self, mode) {
        case (.aePct4h, .simple): "Seen within 4 hours"
        case (.aePct4h, .expert): "4-hour performance (all types)"
        case (.aeType1Pct4h, .simple): "Seen within 4 hours at the main A&E"
        case (.aeType1Pct4h, .expert): "4-hour performance (type 1)"
        case (.aeAttendances, .simple): "A&E visits"
        case (.aeAttendances, .expert): "Attendances (all types)"
        case (.aeDTA12h, .simple): "Waited over 12 hours for a bed"
        case (.aeDTA12h, .expert): "12-hour trolley waits (DTA to admission)"
        case (.aeDTA12hRate, .simple): "Long waits for a bed, per 100 admissions"
        case (.aeDTA12hRate, .expert): "12-hour DTA waits per 100 emergency admissions"
        case (.aeEmergencyAdmissions, .simple): "Admitted in an emergency"
        case (.aeEmergencyAdmissions, .expert): "Emergency admissions (all routes)"
        case (.rttPct18, .simple): "Waiting less than 18 weeks"
        case (.rttPct18, .expert): "RTT incomplete pathways within 18 weeks"
        case (.rttWaiting, .simple): "People waiting"
        case (.rttWaiting, .expert): "RTT waiting list (incomplete pathways)"
        case (.rttOver52, .simple): "Waiting over a year"
        case (.rttOver52, .expert): "52+ week waits"
        case (.rttOver65, .simple): "Waiting over 15 months"
        case (.rttOver65, .expert): "65+ week waits"
        case (.rttOver52Share, .simple): "Share waiting over a year"
        case (.rttOver52Share, .expert): "52+ week waits as % of waiting list"
        case (.cancerFDS, .simple): "Told the result within 4 weeks"
        case (.cancerFDS, .expert): "Faster Diagnosis Standard (28 days)"
        case (.cancer62, .simple): "Treated within 2 months of an urgent referral"
        case (.cancer62, .expert): "62-day referral to first treatment"
        case (.cancer31, .simple): "Treated within a month of agreeing treatment"
        case (.cancer31, .expert): "31-day decision to treat to treatment"
        case (.diagPct6, .simple): "Waiting over 6 weeks for a test"
        case (.diagPct6, .expert): "DM01: % waiting 6+ weeks"
        case (.diagWaiting, .simple): "People waiting for a test"
        case (.diagWaiting, .expert): "Diagnostic waiting list (DM01, 15 key tests)"
        case (.diagOver6, .simple): "Waited over 6 weeks"
        case (.diagOver6, .expert): "6+ week diagnostic waits"
        case (.diagActivity, .simple): "Tests done this month"
        case (.diagActivity, .expert): "Diagnostic activity (waiting list, planned, unscheduled)"
        case (.wfHeadcount, .simple): "People working here"
        case (.wfHeadcount, .expert): "Staff headcount"
        case (.wfFte, .simple): "Full-time equivalent staff"
        case (.wfFte, .expert): "Staff in post (FTE)"
        case (.gpPatients, .simple): "Patients registered"
        case (.gpPatients, .expert): "Registered list size"
        case (.gpPatientsPerGp, .simple): "Patients for each full-time GP"
        case (.gpPatientsPerGp, .expert): "Registered patients per GP FTE"
        }
    }

    func description(_ mode: TermMode) -> String {
        switch (self, mode) {
        case (.aePct4h, .simple):
            "Out of everyone who came to A&E or an urgent treatment centre, the share who were seen and then sent home, admitted or moved elsewhere within 4 hours."
        case (.aePct4h, .expert):
            "Attendances (types 1, 2 and 3, including booked appointments) admitted, transferred or discharged within 4 hours of arrival, as a % of all attendances. Monthly A&E sitrep. Constitutional standard 95%; operational target 82% by March 2027."
        case (.aeType1Pct4h, .simple):
            "The same measure, but only for the main 24-hour A&E department, where the most seriously ill people go."
        case (.aeType1Pct4h, .expert):
            "4-hour performance for type 1 (consultant-led, 24-hour) departments only, including booked appointments."
        case (.aeAttendances, .simple):
            "How many times people came to this organisation's A&E or urgent care services in the month."
        case (.aeAttendances, .expert):
            "Total attendances across types 1, 2 and 3, including booked appointments."
        case (.aeDTA12h, .simple):
            "People who were told they needed to stay in hospital, but then waited more than 12 hours in A&E before a bed was ready."
        case (.aeDTA12h, .expert):
            "Patients waiting over 12 hours from decision to admit (DTA) to admission. Sitrep measure; 12 hours from arrival (ECDS) is considerably higher."
        case (.aeDTA12hRate, .simple):
            "Long waits for a bed for every 100 people admitted in an emergency, so large and small hospitals can be compared fairly."
        case (.aeDTA12hRate, .expert):
            "12-hour DTA-to-admission waits divided by total emergency admissions (via A&E and other routes), × 100."
        case (.aeEmergencyAdmissions, .simple):
            "People who had to stay in hospital unexpectedly, through A&E or another urgent route."
        case (.aeEmergencyAdmissions, .expert):
            "Emergency admissions via type 1, 2 and 3 A&E plus other emergency admissions."
        case (.rttPct18, .simple):
            "Of everyone waiting for planned hospital care, like an operation or specialist appointment, the share who have waited less than 18 weeks since being referred."
        case (.rttPct18, .expert):
            "Incomplete consultant-led RTT pathways with a known clock start waiting 18 weeks or less, all treatment functions. Constitutional standard 92%; 2026/27 target 70% nationally and at least 65% for every trust."
        case (.rttWaiting, .simple):
            "How many people are waiting to start planned treatment here. One person can be waiting for more than one thing."
        case (.rttWaiting, .expert):
            "Incomplete RTT pathways, including those with an unknown clock start date. Counts pathways, not unique patients."
        case (.rttOver52, .simple):
            "People who have been waiting more than a year to start treatment."
        case (.rttOver52, .expert):
            "Incomplete pathways waiting over 52 weeks, including 104+ weeks."
        case (.rttOver65, .simple):
            "People who have been waiting more than 15 months."
        case (.rttOver65, .expert):
            "Incomplete pathways waiting over 65 weeks."
        case (.rttOver52Share, .simple):
            "Out of everyone waiting, the share who have waited over a year. This lets big and small hospitals be compared fairly."
        case (.rttOver52Share, .expert):
            "52+ week incomplete pathways as a proportion of the total waiting list."
        case (.cancerFDS, .simple):
            "People sent urgently by their GP with possible cancer, or found through screening, who were told whether they have cancer within 4 weeks. The target is 80%."
        case (.cancerFDS, .expert):
            "Faster Diagnosis Standard: diagnosis communicated, or cancer ruled out, within 28 days of urgent suspected cancer referral, breast symptomatic referral or screening referral. Provider basis, all routes. Target 80%."
        case (.cancer62, .simple):
            "People with cancer who started their first treatment within 2 months of being urgently referred. The target is 80% by March 2027."
        case (.cancer62, .expert):
            "62-day referral to first definitive treatment, all routes (urgent suspected cancer, screening, consultant upgrade). Provider basis with shared-pathway allocation. Target 80% by March 2027."
        case (.cancer31, .simple):
            "People who started cancer treatment within a month of agreeing a treatment plan with their doctor. The target is 94%."
        case (.cancer31, .expert):
            "31-day decision to treat to treatment, all stages (first and subsequent treatments). Target 94% by March 2027."
        case (.diagPct6, .simple):
            "Out of everyone waiting for a scan or test, such as an MRI, CT scan, ultrasound or endoscopy, the share who have waited 6 weeks or more. The NHS standard is that fewer than 1 in 100 people should wait this long."
        case (.diagPct6, .expert):
            "Patients on the DM01 waiting list for the 15 key diagnostic tests waiting 6 weeks or more from referral, as a % of the total waiting list, provider basis. Operational standard: under 1% waiting 6+ weeks."
        case (.diagWaiting, .simple):
            "How many people are waiting for one of 15 common scans and tests here."
        case (.diagWaiting, .expert):
            "Total DM01 waiting list at month end, summed across commissioners."
        case (.diagOver6, .simple):
            "People who have been waiting 6 weeks or more for a test."
        case (.diagOver6, .expert):
            "Waiting list patients at 6 weeks or more (6–7 week band onwards, including 13+)."
        case (.diagActivity, .simple):
            "How many of these scans and tests were carried out in the month."
        case (.diagActivity, .expert):
            "Total DM01 activity: waiting list, planned (surveillance) and unscheduled tests."
        case (.wfHeadcount, .simple):
            "The number of people employed by this organisation, counting part-time staff as one person each."
        case (.wfHeadcount, .expert):
            "Headcount of staff on the Electronic Staff Record (HCHS workforce), excluding bank and agency staff."
        case (.wfFte, .simple):
            "Staff numbers counted as full-time jobs, so two people working half-time count as one."
        case (.wfFte, .expert):
            "Full-time equivalent staff in post, NHS Digital HCHS workforce statistics. Excludes bank, agency and primary care staff."
        case (.gpPatients, .simple):
            "How many people are registered with this GP surgery."
        case (.gpPatients, .expert):
            "Registered patients (NHS Digital, Patients Registered at a GP Practice)."
        case (.gpPatientsPerGp, .simple):
            "The number of registered patients divided by the number of full-time GPs. A lower number usually means more GP time for each patient. It doesn\u{2019}t count nurses, pharmacists and other staff who also see patients."
        case (.gpPatientsPerGp, .expert):
            "Registered list size divided by fully qualified and trainee GP FTE, including locums, from the GP workforce practice-level file. Practices with estimated GP data or under 1,000 patients are left out of the ranking."
        }
    }

    /// National target as a fraction, where one applies.
    var target: Double? {
        switch self {
        case .aePct4h: Targets.ae4h
        case .rttPct18: Targets.rtt18
        case .cancerFDS: Targets.cancerFDS
        case .cancer62: Targets.cancer62
        case .cancer31: Targets.cancer31
        default: nil
        }
    }

    /// Which direction is good news: true = higher is better, false = lower is better, nil = neither.
    var higherIsBetter: Bool? {
        switch self {
        case .aePct4h, .aeType1Pct4h, .rttPct18, .cancerFDS, .cancer62, .cancer31: true
        case .aeDTA12h, .aeDTA12hRate, .rttWaiting, .rttOver52, .rttOver65, .rttOver52Share: false
        case .diagPct6, .diagOver6, .diagWaiting, .gpPatientsPerGp: false
        case .aeAttendances, .aeEmergencyAdmissions, .diagActivity, .wfFte, .wfHeadcount, .gpPatients: nil
        }
    }

    func directionText(_ mode: TermMode) -> String {
        switch higherIsBetter {
        case true?: "Higher is better"
        case false?: "Lower is better"
        case nil: mode == .simple ? "Neither higher nor lower is better: it shows how busy services are" : "Activity measure: no good or bad direction"
        }
    }

    var isPercent: Bool {
        switch self {
        case .aePct4h, .aeType1Pct4h, .rttPct18, .rttOver52Share, .cancerFDS, .cancer62, .cancer31, .aeDTA12hRate, .diagPct6: true
        default: false
        }
    }

    /// Per-100 rates are stored as fractions but shown as "n per 100".
    var isPer100: Bool { self == .aeDTA12hRate }

    func format(_ v: Double?) -> String {
        guard let v else { return "–" }
        if isPer100 { return (v * 100).formatted(.number.precision(.fractionLength(1))) }
        if isPercent { return v.formatted(.percent.precision(.fractionLength(1))) }
        return Int(v).formatted(.number)
    }
}

/// The groups of figures shown on an organisation page.
enum CareArea {
    case ae, rtt, cancer, diag, workforce, gpPatients, gpStaff

    func title(_ mode: TermMode) -> String {
        switch (self, mode) {
        case (.ae, .simple): "A&E and urgent care"
        case (.ae, .expert): "Urgent and emergency care"
        case (.rtt, .simple): "Waiting for planned care"
        case (.rtt, .expert): "Elective care: referral to treatment"
        case (.cancer, .simple): "Cancer care"
        case (.cancer, .expert): "Cancer waiting times"
        case (.diag, .simple): "Scans and tests"
        case (.diag, .expert): "Diagnostic waiting times (DM01)"
        case (.workforce, .simple): "Staff"
        case (.workforce, .expert): "Workforce (HCHS)"
        case (.gpPatients, .simple): "Patients"
        case (.gpPatients, .expert): "Registered population"
        case (.gpStaff, .simple): "Doctors, nurses and other staff"
        case (.gpStaff, .expert): "General practice workforce"
        }
    }

    var systemImage: String {
        switch self {
        case .ae: "cross.case.fill"
        case .rtt: "calendar.badge.clock"
        case .cancer: "stethoscope"
        case .diag: "waveform.path.ecg.rectangle"
        case .workforce: "person.3.fill"
        case .gpPatients: "person.2.fill"
        case .gpStaff: "person.badge.shield.checkmark.fill"
        }
    }
}

/// Staff group names in both wordings, keyed by the pipeline's group id.
enum StaffGroup {
    static func title(_ key: String, _ mode: TermMode) -> String {
        switch (key, mode) {
        case ("doctors", .simple): "Doctors"
        case ("doctors", .expert): "HCHS doctors"
        case ("nurses", .simple): "Nurses"
        case ("nurses", .expert): "Nurses & health visitors"
        case ("midwives", _): "Midwives"
        case ("ambulance", .simple): "Paramedics and ambulance crews"
        case ("ambulance", .expert): "Ambulance staff"
        case ("stt", .simple): "Scientists and therapists"
        case ("stt", .expert): "Scientific, therapeutic & technical"
        case ("support", .simple): "Healthcare assistants and other clinical support"
        case ("support", .expert): "Support to clinical staff"
        case ("infrastructure", .simple): "Admin, estates and managers"
        case ("infrastructure", .expert): "NHS infrastructure support"
        default: key.capitalized
        }
    }
}

/// Plain-English names for the Fingertips indicators shown in Simple mode.
enum AreaTerms {
    static let simple: [Int: (name: String, about: String)] = [
        90366: ("How long people live", "Average number of years a baby born here can expect to live."),
        90362: ("Years lived in good health", "Average number of years a baby born here can expect to live in good health."),
        108: ("Early deaths (under 75)", "Deaths before age 75 from any cause, per 100,000 people."),
        40401: ("Early deaths from heart disease and stroke", "Deaths before 75 from heart and circulatory disease, per 100,000 people."),
        40501: ("Early deaths from cancer", "Deaths before 75 from cancer, per 100,000 people."),
        92196: ("Babies who die before their first birthday", "Per 1,000 live births."),
        92443: ("Adults who smoke", "Share of adults who smoke."),
        93881: ("Adults living with obesity", "Share of adults with a BMI of 30 or more."),
        20601: ("Children overweight when starting school", "Share of 4 to 5 year olds who are overweight or living with obesity."),
        93014: ("Adults who are physically active", "Share of adults doing at least 150 minutes of exercise a week."),
        241: ("People with diabetes", "Share of patients registered with GPs who have diabetes."),
        848: ("People with depression", "Share of adult GP patients recorded as having depression."),
        22401: ("Older people admitted after a fall", "Emergency hospital admissions after a fall, for people 65 and over, per 100,000."),
        93553: ("How deprived the area is", "Index of Multiple Deprivation score. Higher means more deprived."),
    ]
}
