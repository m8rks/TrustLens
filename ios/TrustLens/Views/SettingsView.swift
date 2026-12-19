import SwiftUI

struct SettingsView: View {
    @AppStorage("dataBaseURL") private var dataBaseURL = ""
    @State private var index: DataIndex?
    @State private var status: String?
    @AppStorage(RefreshNotifier.enabledKey) private var notify = false
    @State private var notifyNote: String?

    private static let collections: [(key: String, label: String)] =
        [("ae", "A&E"), ("rtt", "Waiting list (RTT)"), ("cancer", "Cancer"), ("diag", "Diagnostic tests"),
         ("workforce", "Hospital staff"), ("gp", "GP practice staff"), ("gpPatients", "GP patients"), ("cqc", "CQC ratings")]

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    FeedbackView()
                } label: {
                    Label("Send feedback or request a feature", systemImage: "bubble.left.and.text.bubble.right.fill")
                }
            }

            Section {
                ModePicker()
            } header: {
                Text("Simple or Expert")
            } footer: {
                Text("This only changes how things are shown, not the figures. Simple uses everyday words, plain-English explanations and a \u{201C}better or worse than England\u{201D} summary. Expert uses NHS and social care terms, technical definitions, and extra charts such as the national scale with the target marked.")
            }

            Section {
                Toggle("Tell me when new figures arrive", isOn: Binding(get: { notify }, set: { on in
                    Task { await setNotify(on) }
                }))
                if notify {
                    Button("Send a test notification") {
                        Task {
                            await RefreshNotifier.sendTest()
                            notifyNote = "A test notification will appear in 5 seconds. You can leave the app to see it on the Lock Screen."
                        }
                    }
                    Button("Check for new figures now") {
                        Task {
                            let newer = await RefreshNotifier.checkForNewData(notify: true)
                            notifyNote = newer.isEmpty ? "No new figures since the last check." : "New figures found: you\u{2019}ll see a notification."
                        }
                    }
                }
                if let notifyNote { Text(notifyNote).font(.footnote).foregroundStyle(.secondary) }
            } header: {
                Text("Notifications")
            } footer: {
                Text("NHS England and NHS Digital publish new figures each month, and Care Compass updates soon after. iOS checks in the background a few times a day, so a notification can arrive some hours after an update. Background App Refresh must be on for Care Compass in iOS Settings.")
            }

            Section {
                if let index {
                    LabeledContent("Organisations", value: index.orgs.count.formatted())
                    ForEach(Self.collections, id: \.key) { item in
                        if let src = index.sources[item.key] {
                            LabeledContent(item.label, value: MonthFormat.label(src.latest))
                        }
                    }
                } else {
                    Text(status ?? "Checking\u{2026}").foregroundStyle(.secondary)
                }
            } header: {
                Text("Latest data")
            }

            Section {
                TextField(AppConfig.defaultDataBaseURL, text: $dataBaseURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .font(.footnote.monospaced())
                Button("Check data source") { Task { await check() } }
            } header: {
                Text("Data source")
            } footer: {
                Text("The folder that holds index.json, made by the data pipeline. Leave blank to use the built-in address. Restart the app after changing it.")
            }

            Section("About") {
                Text("Care Compass is an independent app. It is not made or endorsed by the NHS. It shows official statistics from NHS England, NHS Digital (workforce and GP practice data), the NHS Organisation Data Service, the Office for Health Improvement and Disparities (Fingertips) and postcodes.io (Office for National Statistics data).")
                Text("Contains public sector information licensed under the Open Government Licence v3.0.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("More")
        .task { await check() }
    }

    private func setNotify(_ on: Bool) async {
        if on {
            guard await RefreshNotifier.requestPermission() else {
                notify = false
                notifyNote = "Notifications are turned off for Care Compass. Turn them on in iOS Settings > Notifications > Care Compass, then try again."
                return
            }
            notify = true
            notifyNote = nil
            await RefreshNotifier.checkForNewData(notify: false)
        } else {
            notify = false
        }
        RefreshNotifier.schedule()
    }

    private func check() async {
        index = nil
        status = "Checking\u{2026}"
        do {
            index = try await PerformanceClient.index()
        } catch {
            status = "Couldn\u{2019}t read the data source: \(error.localizedDescription)"
        }
    }
}
