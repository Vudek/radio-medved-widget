import SwiftUI
import UIKit

extension Color {
    init(hex: String, fallback: Color = Color(red: 1, green: 0.54, blue: 0)) {
        var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let int = UInt64(value, radix: 16) else {
            self = fallback
            return
        }
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self = Color(red: r, green: g, blue: b)
    }
}

let rmBg = Color(hex: "#121212")
let rmBgElev = Color(hex: "#181818")
let rmBgElev2 = Color(hex: "#282828")
let rmOrange = Color(hex: "#FF8A00")
let rmOrangeLight = Color(hex: "#FFA12E")
let rmOrangeGradient = LinearGradient(
    colors: [rmOrange, rmOrangeLight],
    startPoint: .topLeading,
    endPoint: .bottomTrailing
)
let rmOrangeButtonGradient = LinearGradient(
    colors: [rmOrange, rmOrange],
    startPoint: .leading,
    endPoint: .trailing
)
let rmLive = Color(hex: "#FF2D55")
let rmGreen = Color(hex: "#00D97A")
let rmTextSub = Color(hex: "#B3B3B3")
let rmTextMuted = Color(hex: "#6A6A6A")
let rmBorder = Color.white.opacity(0.07)

func rmFont(_ size: CGFloat, _ weight: Font.Weight = .regular, italic: Bool = false) -> Font {
    let face: String
    switch weight {
    case .thin: face = "Light"
    case .light: face = "Light"
    case .medium: face = "Medium"
    case .semibold: face = "SemiBold"
    case .bold: face = "Bold"
    case .heavy: face = "ExtraBold"
    case .black: face = "Black"
    default: face = "Regular"
    }
    let postScriptName: String
    if italic {
        postScriptName = face == "Regular" ? "Figtree-Italic" : "Figtree-\(face)Italic"
    } else {
        postScriptName = face == "Regular" ? "Figtree-Regular" : "Figtree-\(face)"
    }
    return Font.custom(postScriptName, size: size)
}

struct RmBackground<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ZStack {
            rmBg.ignoresSafeArea()
            RadialGradient(
                colors: [rmOrange.opacity(0.16), rmOrange.opacity(0.03), .clear],
                center: UnitPoint(x: 0.5, y: -0.05),
                startRadius: 10,
                endRadius: 460
            )
            .ignoresSafeArea()
            content
        }
        .preferredColorScheme(.dark)
    }
}

struct GlassCardModifier: ViewModifier {
    var padding: CGFloat = 16
    var cornerRadius: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(rmBgElev)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(rmBorder, lineWidth: 1)
            )
    }
}

extension View {
    func glassCard(padding: CGFloat = 16, cornerRadius: CGFloat = 20) -> some View {
        modifier(GlassCardModifier(padding: padding, cornerRadius: cornerRadius))
    }
}

struct ScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct ScreenHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var onBack: (() -> Void)? = nil
    let trailing: () -> Trailing

    init(
        title: String,
        subtitle: String? = nil,
        onBack: (() -> Void)? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 8) {
            if let onBack = onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 2) {
                if let subtitle = subtitle, !subtitle.isEmpty {
                    Text(subtitle.uppercased())
                        .font(rmFont(10, .bold))
                        .tracking(1.2)
                        .foregroundColor(rmOrange)
                }
                Text(title)
                    .font(rmFont(28, .heavy))
                    .foregroundColor(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer(minLength: 6)
            trailing()
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }
}

extension ScreenHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, onBack: (() -> Void)? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
        self.trailing = { EmptyView() }
    }
}

struct SectionTitle: View {
    let title: String
    var actionTitle: String?
    var action: () -> Void

    init(title: String, actionTitle: String? = nil, action: @escaping () -> Void = {}) {
        self.title = title
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        HStack {
            Text(title)
                .font(rmFont(20, .heavy))
                .foregroundColor(.white)
            Spacer()
            if let actionTitle = actionTitle {
                Button(actionTitle, action: action)
                    .font(rmFont(12, .bold))
                    .foregroundColor(rmOrange)
                    .buttonStyle(.plain)
            }
        }
    }
}

struct PrimaryPillButton: View {
    let title: String
    var icon: String? = nil
    var isLoading: Bool = false
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .black))
                        .scaleEffect(0.75)
                } else if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .bold))
                }
                Text(title)
                    .font(rmFont(14, .heavy))
            }
            .foregroundColor(isEnabled ? .black : .white.opacity(0.35))
            .frame(maxWidth: .infinity, minHeight: 46)
            .padding(.horizontal, 18)
            .background(
                Capsule().fill(isEnabled ? rmOrange : Color.white.opacity(0.08))
            )
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(!isEnabled || isLoading)
    }
}

struct SecondaryPillButton: View {
    let title: String
    var icon: String? = nil
    var isLoading: Bool = false
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .scaleEffect(0.7)
                } else if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                }
                Text(title)
                    .font(rmFont(13, .bold))
            }
            .foregroundColor(isEnabled ? .white : .white.opacity(0.3))
            .frame(minHeight: 42)
            .padding(.horizontal, 16)
            .background(
                Capsule().fill(Color.white.opacity(isEnabled ? 0.08 : 0.04))
            )
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(!isEnabled || isLoading)
    }
}

struct ChipButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(rmFont(12, .bold))
                .foregroundColor(selected ? .black : rmTextSub)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    Capsule().fill(selected ? rmOrange : Color.white.opacity(0.06))
                )
                .overlay(
                    Capsule().stroke(selected ? rmOrange : Color.white.opacity(0.08), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

struct CoverArt: View {
    let url: String?
    var cornerRadius: CGFloat = 14
    var fallbackAsset: String = "RadioLogo"

    var body: some View {
        GeometryReader { proxy in
            AsyncImage(url: URL(string: url ?? "")) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                case .failure:
                    fallback
                case .empty:
                    ZStack {
                        Color.white.opacity(0.04)
                        ProgressView().tint(rmOrange).scaleEffect(0.7)
                    }
                @unknown default:
                    fallback
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .background(Color.white.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var fallback: some View {
        Image(fallbackAsset)
            .resizable()
            .scaledToFill()
    }
}

struct ChannelLogo: View {
    let channelId: String
    let url: String?
    var size: CGFloat = 44

    var body: some View {
        CoverArt(
            url: url,
            cornerRadius: max(8, size * 0.26),
            fallbackAsset: channelId == "zoomer" ? "ChannelZoomer" : "ChannelMedved"
        )
        .frame(width: size, height: size)
    }
}

struct MediaRow: View {
    let title: String
    let subtitle: String
    let coverURL: String?
    let onTap: () -> Void
    var leading: AnyView? = nil
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: 11) {
            if let leading = leading {
                leading.frame(width: 38)
            }
            CoverArt(url: coverURL, cornerRadius: 12)
                .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.isEmpty ? "Без названия" : title)
                    .font(rmFont(14, .semibold))
                    .foregroundColor(.white)
                    .lineLimit(1)
                Text(subtitle)
                    .font(rmFont(12, .regular))
                    .foregroundColor(rmTextSub)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let trailing = trailing {
                trailing
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }
}

struct LoadingView: View {
    var text: String = "Загрузка..."

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
                .tint(rmOrange)
            Text(text)
                .font(rmFont(13, .regular))
                .foregroundColor(rmTextSub)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }
}

struct EmptyStateView: View {
    let title: String
    var subtitle: String? = nil
    var systemImage: String = "radio"

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 28, weight: .medium))
                .foregroundColor(.white.opacity(0.32))
                .frame(width: 62, height: 62)
                .background(RoundedRectangle(cornerRadius: 20).fill(rmBgElev))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(rmBorder, lineWidth: 1))
            Text(title)
                .font(rmFont(16, .bold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
            if let subtitle = subtitle {
                Text(subtitle)
                    .font(rmFont(13, .regular))
                    .foregroundColor(rmTextSub)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.vertical, 28)
    }
}

struct ErrorBannerView: View {
    let message: String?

    var body: some View {
        if let message = message, !message.isEmpty {
            Text(message)
                .font(rmFont(12, .semibold))
                .foregroundColor(rmLive)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 13).fill(rmLive.opacity(0.12)))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(rmLive.opacity(0.28), lineWidth: 1))
        }
    }
}

struct SuccessBannerView: View {
    let message: String?

    var body: some View {
        if let message = message, !message.isEmpty {
            Text(message)
                .font(rmFont(12, .semibold))
                .foregroundColor(rmGreen)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 13).fill(rmGreen.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(rmGreen.opacity(0.25), lineWidth: 1))
        }
    }
}

struct RmTextField: View {
    let placeholder: String
    @Binding var text: String
    var secure: Bool = false
    var keyboard: UIKeyboardType = .default
    var leadingSystemImage: String? = nil
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: 10) {
            if let icon = leadingSystemImage {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.white.opacity(0.35))
            }
            Group {
                if secure {
                    SecureField(placeholder, text: $text)
                } else {
                    TextField(placeholder, text: $text)
                }
            }
            .font(rmFont(14, .regular))
            .foregroundColor(.white)
            .textFieldStyle(.plain)
            .keyboardType(keyboard)
            .disableAutocorrection(true)
            .autocapitalization(keyboard == .emailAddress ? .none : .sentences)
            if let trailing = trailing {
                trailing
            }
        }
        .padding(.horizontal, 13)
        .frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color.black.opacity(0.32)))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.10), lineWidth: 1))
    }
}

@MainActor
func openExternalURL(_ urlString: String?) {
    guard let urlString = urlString, !urlString.isEmpty, let url = URL(string: urlString) else { return }
    UIApplication.shared.open(url)
}

func isoDate(_ value: String?) -> Date? {
    guard let value = value, !value.isEmpty else { return nil }
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = formatter.date(from: value) { return date }
    formatter.formatOptions = [.withInternetDateTime]
    return formatter.date(from: value)
}

func formatTime(_ iso: String?) -> String {
    guard let date = isoDate(iso) else { return "" }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ru_RU")
    formatter.dateFormat = "HH:mm"
    return formatter.string(from: date)
}

func formatDateTime(_ iso: String?) -> String {
    guard let date = isoDate(iso) else { return iso ?? "" }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ru_RU")
    formatter.dateFormat = "dd.MM.yyyy HH:mm"
    return formatter.string(from: date)
}

func formatDuration(_ seconds: Double) -> String {
    let total = max(0, Int(seconds))
    return String(format: "%d:%02d", total / 60, total % 60)
}

func formatCount(_ value: Int) -> String {
    if value >= 1_000_000 {
        return String(format: "%.1fM", Double(value) / 1_000_000)
    }
    if value >= 1_000 {
        return String(format: "%.1fK", Double(value) / 1_000)
    }
    return "\(value)"
}

func relativeDayLabel(_ date: Date) -> String {
    let calendar = Calendar(identifier: .gregorian)
    let zone = TimeZone(identifier: "Europe/Moscow") ?? TimeZone.current
    var calendarWithZone = calendar
    calendarWithZone.timeZone = zone
    let today = Date()
    if calendarWithZone.isDate(date, inSameDayAs: today) { return "Сегодня" }
    if let yesterday = calendarWithZone.date(byAdding: .day, value: -1, to: today),
       calendarWithZone.isDate(date, inSameDayAs: yesterday) {
        return "Вчера"
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ru_RU")
    formatter.calendar = calendarWithZone
    formatter.timeZone = zone
    formatter.dateFormat = "dd.MM.yyyy"
    return formatter.string(from: date)
}

func dateKey(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "Europe/Moscow") ?? TimeZone.current
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.string(from: date)
}

func parseDateKey(_ key: String) -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "Europe/Moscow") ?? TimeZone.current
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: key) ?? Date()
}
