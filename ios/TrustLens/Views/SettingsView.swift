import SwiftUI

struct SettingsView: View {
    @AppStorage("dataBaseURL") private var dataBaseURL = ""
    @State private var index: DataIndex?
    @State private var status: String?

    private static let collections: [(key: String, label: String)] =
        [("ae", "A&E"), ("rtt", "Waiting list (RTT)"), ("cancer", "Cancer")]

    var body: some View {
        Form {
            Section {
                ModePicker()
            } header: {
                Text("Wording")
            } footer: {
                Text("Simple uses everyday language and explains each measure. Expert uses NHS and social care terms and technical definitions. You can also switch on any organisation page.")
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
                Text("Latest NHS England data")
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
                Text("TrustLens is an independent app. It is not made or endorsed by the NHS. It shows official statistics from NHS England, the NHS Organisation Data Service, the Office for Health Improvement and Disparities (Fingertips) and postcodes.io (Office for National Statistics data).")
                Text("Contains public sector information licensed under the Open Government Licence v3.0.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Settings")
        .task { await check() }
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
