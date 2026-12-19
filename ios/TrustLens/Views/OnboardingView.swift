import SwiftUI

/// First launch: what the app does, and Simple or Expert.
struct OnboardingView: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let done: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "cross.case.circle.fill")
                        .font(.system(size: 54))
                        .foregroundStyle(Theme.blue)
                    Text("Welcome to Care Compass").font(.largeTitle.bold())
                    Text("Understand the health and care services near you.")
                        .font(.title3).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 14) {
                    feature("magnifyingglass", "Find hospitals, GP surgeries and care homes", "Search by name or postcode, or use your location.")
                    feature("map.fill", "See them on a map", "Hospitals with an A&E show a red ambulance.")
                    feature("chart.bar.fill", "Check how they\u{2019}re doing", "Waiting times, inspection ratings, staff and more, compared with the rest of England.")
                    feature("bell.badge.fill", "Hear about new figures", "Turn on notifications in More.")
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("How would you like things explained?").font(.title3.bold())
                    choice(.simple, "Simple", "Everyday words and short explanations.",
                           example: "\u{201C}Seen within 4 hours: 73%. Worse than the England average.\u{201D}")
                    choice(.expert, "Expert", "NHS and social care terms, technical definitions and extra charts.",
                           example: "\u{201C}4-hour performance (all types): 73.0%. Target 82%.\u{201D}")
                    Text("You can change this at any time in More.").font(.footnote).foregroundStyle(.secondary)
                }

                Button(action: done) {
                    Text("Get started").font(.headline)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Theme.heroGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .foregroundStyle(.white)
                }
                Text("Care Compass is independent and isn\u{2019}t made by the NHS. In an emergency call 999.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(24)
        }
        .background(Theme.page.ignoresSafeArea())
        .interactiveDismissDisabled()
    }

    private func feature(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.headline).foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Theme.heroGradient, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func choice(_ value: TermMode, _ title: String, _ text: String, example: String) -> some View {
        let on = mode == value
        return Button {
            withAnimation(.snappy) { mode = value }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(on ? Theme.blue : Color.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(text).font(.subheadline).foregroundStyle(.secondary)
                    Text(example).font(.footnote.italic()).foregroundStyle(Theme.midBlue)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(on ? Theme.blue : Color.primary.opacity(0.08), lineWidth: on ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
