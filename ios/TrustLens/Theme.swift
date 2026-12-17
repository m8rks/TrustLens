import SwiftUI
import UIKit

/// App colours. Blues come from one sequential ramp; aqua is the complementary
/// accent; status colours are reserved for "meets / misses target" and always
/// appear with an icon and a word, never colour alone.
enum Theme {
    // Brand blues
    static let blue = Color(light: 0x257DE0, dark: 0x338CED)
    static let deepBlue = Color(light: 0x0E3D7E, dark: 0x0F4A96)
    static let midBlue = Color(light: 0x1B64BE, dark: 0x2370CD)
    static let paleBlue = Color(light: 0xE8F1FD, dark: 0x13243A)

    // Complementary accent
    static let aqua = Color(light: 0x00A888, dark: 0x00B894)

    // Status (reserved)
    static let good = Color(light: 0x006C10, dark: 0x53C556)
    static let warning = Color(light: 0xB86E00, dark: 0xFBB315)
    static let critical = Color(light: 0xC62828, dark: 0xEB6263)

    // Chart chrome
    static let peer = Color(light: 0xC9D3E0, dark: 0x3A4452)      // other trusts
    static let englandInk = Color(light: 0x666666, dark: 0x9C9C9C)

    // Surfaces
    static let page = Color(light: 0xF3F6FB, dark: 0x0B0F14)
    static let card = Color(light: 0xFFFFFF, dark: 0x171C23)

    static let heroGradient = LinearGradient(colors: [deepBlue, midBlue, blue],
                                             startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension Color {
    /// A colour with separate light and dark mode values.
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Rounded card used for every block of content.
struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06)))
            .shadow(color: Theme.deepBlue.opacity(0.06), radius: 12, y: 4)
    }
}

/// Section heading with an icon in a tinted circle.
struct SectionHeading: View {
    let title: String
    let subtitle: String?
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Theme.heroGradient, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title3.bold())
                if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
            }
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// "Meets target" / "Below target" chip: icon + word + colour.
struct StatusChip: View {
    let meets: Bool
    var body: some View {
        Label(meets ? "Meets target" : "Below target",
              systemImage: meets ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(meets ? Theme.good : Theme.warning)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background((meets ? Theme.good : Theme.warning).opacity(0.12), in: Capsule())
    }
}

/// Simple / Expert switch, shown at the top of data screens.
struct ModePicker: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    var body: some View {
        Picker("Wording", selection: $mode) {
            ForEach(TermMode.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .accessibilityHint("Switches between plain English and health and care terminology")
    }
}
