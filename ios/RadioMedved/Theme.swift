import SwiftUI
import UIKit

// MARK: - Color tokens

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

private func rmHexUIColor(_ hex: String) -> UIColor {
    var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.hasPrefix("#") { value.removeFirst() }
    guard value.count == 6, let int = UInt64(value, radix: 16) else {
        return .label
    }
    return UIColor(
        red: CGFloat((int >> 16) & 0xFF) / 255.0,
        green: CGFloat((int >> 8) & 0xFF) / 255.0,
        blue: CGFloat(int & 0xFF) / 255.0,
        alpha: 1
    )
}

private func rmDynamicColor(
    light: String,
    dark: String,
    lightHigh: String? = nil,
    darkHigh: String? = nil
) -> Color {
    let lightColor = rmHexUIColor(light)
    let darkColor = rmHexUIColor(dark)
    let lightHighColor = lightHigh.map(rmHexUIColor) ?? lightColor
    let darkHighColor = darkHigh.map(rmHexUIColor) ?? darkColor
    let provider = UIColor(dynamicProvider: { traits in
        let increased = traits.accessibilityContrast == .high
        if traits.userInterfaceStyle == .dark {
            if increased {
                return darkHighColor
            }
            return darkColor
        }
        if increased {
            return lightHighColor
        }
        return lightColor
    })
    return Color(uiColor: provider)
}

// Brand orange is used as a fill with black content (8.89:1), never as
// small text on light surfaces. Text/control tint has adaptive variants.
let rmOrange = Color(hex: "#FF8A00")
// Filled brand controls: deep accessible orange with white text in Light Mode
// (6.1:1) and the signature bright orange with black text in Dark Mode (8.89:1).
let rmAccentFill = rmDynamicColor(
    light: "#A84200", dark: "#FF8A00",
    lightHigh: "#7A2F00", darkHigh: "#FFA12E"
)
let rmOnAccent = rmDynamicColor(light: "#FFFFFF", dark: "#000000")
let rmAccentText = rmDynamicColor(
    light: "#A84200", dark: "#FFA12E",
    lightHigh: "#7A2F00", darkHigh: "#FFC078"
)
let rmOrangeLight = rmAccentText
let rmOrangeGradient = LinearGradient(
    colors: [Color(hex: "#FF8A00"), Color(hex: "#FFB454")],
    startPoint: .topLeading,
    endPoint: .bottomTrailing
)
let rmOrangeButtonGradient = LinearGradient(
    colors: [rmOrange, rmOrange],
    startPoint: .leading,
    endPoint: .trailing
)

let rmBg = rmDynamicColor(light: "#F2F2F7", dark: "#121212", lightHigh: "#FFFFFF", darkHigh: "#0A0A0A")
let rmBgElev = rmDynamicColor(light: "#FFFFFF", dark: "#1C1C1E", lightHigh: "#FFFFFF", darkHigh: "#242426")
let rmBgElev2 = rmDynamicColor(light: "#E5E5EA", dark: "#2C2C2E", lightHigh: "#D1D1D6", darkHigh: "#3A3A3C")
let rmText = rmDynamicColor(light: "#000000", dark: "#FFFFFF")
let rmTextSub = rmDynamicColor(
    light: "#595960", dark: "#B8B8BF",
    lightHigh: "#3C3C43", darkHigh: "#E5E5EA"
)
let rmTextMuted = rmDynamicColor(
    light: "#6B6B72", dark: "#9A9AA2",
    lightHigh: "#4A4A52", darkHigh: "#C7C7CC"
)

// Live/status red: fills always carry white bold text (>= 4.65:1);
// rmLiveText is the accessible variant for text and icons on surfaces.
let rmLive = rmDynamicColor(
    light: "#C4002B", dark: "#E0244A",
    lightHigh: "#90001F", darkHigh: "#C4002B"
)
let rmLiveText = rmDynamicColor(
    light: "#B00026", dark: "#FF6B7F",
    lightHigh: "#86001B", darkHigh: "#FFA3B0"
)
let rmGreen = rmDynamicColor(
    light: "#006B33", dark: "#3CD67C",
    lightHigh: "#004D25", darkHigh: "#7BEBA7"
)
let rmBorder = Color(uiColor: .separator)
let rmFieldFill = Color(uiColor: .tertiarySystemFill)

// MARK: - Typography

private func rmTextStyle(for size: CGFloat) -> Font.TextStyle {
    if size < 12 { return .caption2 }
    if size < 13 { return .caption }
    if size < 15 { return .footnote }
    if size < 16 { return .subheadline }
    if size < 18 { return .body }
    if size < 22 { return .title3 }
    if size < 26 { return .title2 }
    if size < 32 { return .title }
    return .largeTitle
}

/// Figtree is reserved for brand headings, display copy and the equalizer.
/// Sizes never fall below Apple's 11 pt iOS minimum and scale with Dynamic Type.
func rmFont(_ size: CGFloat, _ weight: Font.Weight = .regular, italic: Bool = false) -> Font {
    let face: String
    if weight == .black {
        face = "Black"
    } else if weight == .heavy {
        face = "ExtraBold"
    } else if weight == .bold {
        face = "Bold"
    } else if weight == .semibold {
        face = "SemiBold"
    } else if weight == .medium {
        face = "Medium"
    } else if weight == .light || weight == .thin || weight == .ultraLight {
        face = "Light"
    } else {
        face = "Regular"
    }
    let postScriptName: String
    if italic {
        postScriptName = face == "Regular" ? "Figtree-Italic" : "Figtree-\(face)Italic"
    } else {
        postScriptName = face == "Regular" ? "Figtree-Regular" : "Figtree-\(face)"
    }
    return Font.custom(postScriptName, size: max(11, size), relativeTo: rmTextStyle(for: size))
}

func rmPlural(_ count: Int, one: String, few: String, many: String) -> String {
    let n = abs(count) % 100
    if n >= 11 && n <= 19 { return many }
    switch n % 10 {
    case 1: return one
    case 2, 3, 4: return few
    default: return many
    }
}

func rmCount(_ count: Int, _ one: String, _ few: String, _ many: String) -> String {
    "\(count) \(rmPlural(count, one: one, few: few, many: many))"
}

// MARK: - Haptics

@MainActor
enum RmHaptics {
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

// MARK: - Surfaces

struct RmBackground<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ZStack {
            rmBg.ignoresSafeArea()
            RadialGradient(
                colors: [
                    rmOrange.opacity(colorScheme == .dark ? 0.16 : 0.08),
                    rmOrange.opacity(colorScheme == .dark ? 0.03 : 0.02),
                    .clear,
                ],
                center: UnitPoint(x: 0.5, y: -0.05),
                startRadius: 10,
                endRadius: 420
            )
            .ignoresSafeArea()
            content
        }
    }
}

struct RmCardModifier: ViewModifier {
    var padding: CGFloat = 16
    var cornerRadius: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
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
    func rmCard(padding: CGFloat = 16, cornerRadius: CGFloat = 20) -> some View {
        modifier(RmCardModifier(padding: padding, cornerRadius: cornerRadius))
    }
}

// MARK: - Button styles

struct ScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.76 : 1)
    }
}

struct RmRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(configuration.isPressed ? rmFieldFill : Color.clear)
            )
            .opacity(configuration.isPressed ? 0.86 : 1)
    }
}

struct RmIconButton: View {
    let systemName: String
    let accessibilityLabel: String
    var size: CGFloat = 18
    var tint: Color = rmText
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
}

struct PrimaryPillButton: View {
    let title: String
    var icon: String? = nil
    var isLoading: Bool = false
    var loadingTitle: String? = nil
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: rmOnAccent))
                        .scaleEffect(0.85)
                } else if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .bold))
                }
                Text(isLoading ? (loadingTitle ?? title) : title)
                    .font(.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .foregroundColor(isEnabled ? rmOnAccent : rmTextSub)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(
                Capsule().fill(isEnabled ? rmAccentFill : rmFieldFill)
            )
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(!isEnabled || isLoading)
        .accessibilityLabel(isLoading ? (loadingTitle ?? title) : title)
    }
}

struct SecondaryPillButton: View {
    let title: String
    var icon: String? = nil
    var isLoading: Bool = false
    var loadingTitle: String? = nil
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: rmText))
                        .scaleEffect(0.75)
                } else if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 14, weight: .semibold))
                }
                Text(isLoading ? (loadingTitle ?? title) : title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .foregroundColor(isEnabled ? rmText : rmTextSub)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                Capsule().fill(isEnabled ? rmFieldFill : rmFieldFill.opacity(0.6))
            )
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(!isEnabled || isLoading)
        .accessibilityLabel(isLoading ? (loadingTitle ?? title) : title)
    }
}

struct ChipButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(selected ? rmOnAccent : rmText)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(
                    Capsule().fill(selected ? rmAccentFill : rmFieldFill)
                )
                .overlay(
                    Capsule().stroke(selected ? Color.clear : rmBorder, lineWidth: 1)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(ScaleButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Media components

struct CoverArt: View {
    let url: String?
    var cornerRadius: CGFloat = 12
    var fallbackAsset: String = "RadioLogo"

    var body: some View {
        GeometryReader { proxy in
            AsyncImage(url: url.flatMap { URL(string: $0) }) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                case .failure:
                    fallback
                case .empty:
                    ZStack {
                        rmFieldFill
                        ProgressView().tint(rmAccentText)
                    }
                @unknown default:
                    fallback
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .background(rmFieldFill)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }

    private var fallback: some View {
        ZStack {
            // Brand logo assets are white on transparent; keep them on the
            // dark brand tile in both appearance modes.
            Color(hex: "#121212")
            Image(fallbackAsset)
                .resizable()
                .scaledToFit()
                .padding(6)
        }
    }
}

struct ChannelLogo: View {
    let channelId: String
    let url: String?
    var size: CGFloat = 44

    var body: some View {
        let newYear = channelId == "medved" && NewYearEvent.isActive()
        CoverArt(
            url: newYear ? nil : url,
            cornerRadius: max(8, size * 0.24),
            fallbackAsset: newYear ? "NewYearLogo" : (channelId == "zoomer" ? "ChannelZoomer" : "ChannelMedved")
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
    var showsDisclosure: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    if let leading = leading {
                        leading.frame(minWidth: 28)
                    }
                    CoverArt(url: coverURL, cornerRadius: 10)
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title.isEmpty ? "Без названия" : title)
                            .font(.body.weight(.semibold))
                            .foregroundColor(rmText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(subtitle)
                            .font(.subheadline)
                            .foregroundColor(rmTextSub)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(title.isEmpty ? "Без названия" : title)
            .accessibilityValue(subtitle)
            if let trailing = trailing {
                trailing
            }
            if showsDisclosure {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(rmTextMuted)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Квадратная обложка на всю ширину колонки в многоколоночных сетках iPad.
struct SquareCoverArt: View {
    let url: String?
    var cornerRadius: CGFloat = 16

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay(CoverArt(url: url, cornerRadius: cornerRadius))
    }
}

/// Карточка трека для сеток iPad: те же данные и действия, что и в MediaRow.
struct MediaCard: View {
    let title: String
    let subtitle: String
    let coverURL: String?
    let onTap: () -> Void
    var leading: AnyView? = nil
    var trailing: AnyView? = nil

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    if let leading = leading {
                        leading.frame(minWidth: 28)
                    }
                    CoverArt(url: coverURL, cornerRadius: 12)
                        .frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title.isEmpty ? "Без названия" : title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(rmText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundColor(rmTextSub)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(title.isEmpty ? "Без названия" : title)
            .accessibilityValue(subtitle)
            if let trailing = trailing {
                trailing
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(rmBgElev))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(rmBorder, lineWidth: 1))
    }
}

// MARK: - Adaptive layout (iPhone / iPad, Split View, Stage Manager)

enum RmAdaptive {
    /// Максимальная ширина контентной области iPad: карточки и строки не растягиваются.
    static let contentMaxWidth: CGFloat = 1120
    /// Ширина читаемой колонки для форм, профиля, теста и деталей трека.
    static let readableWidth: CGFloat = 760
    /// Постоянная боковая панель вкладок на iPad в широком окне.
    static let sidebarWidth: CGFloat = 232
    /// Компактная иконочная панель в портрете и узком Split View.
    static let railWidth: CGFloat = 88
    /// Минимальная ширина окна, при которой боковая панель показывает подписи.
    static let fullSidebarMinWidth: CGFloat = 1100
    /// Минимальная ширина контента для двухколоночной главной.
    static let twoColumnMinWidth: CGFloat = 820

    static func gridColumns(minimum: CGFloat, spacing: CGFloat = 12) -> [GridItem] {
        [GridItem(.adaptive(minimum: minimum), spacing: spacing)]
    }
}

/// Прокручиваемая страница для iPad: фирменный фон, отступы и ограниченная ширина.
struct RmWideScroll<Content: View>: View {
    var maxWidth: CGFloat = RmAdaptive.contentMaxWidth
    var spacing: CGFloat = 16
    let content: Content

    init(
        maxWidth: CGFloat = RmAdaptive.contentMaxWidth,
        spacing: CGFloat = 16,
        @ViewBuilder content: () -> Content
    ) {
        self.maxWidth = maxWidth
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        RmBackground {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: spacing) {
                    content
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: maxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct RmReadableListModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let maxWidth: CGFloat

    @ViewBuilder
    func body(content: Content) -> some View {
        if horizontalSizeClass == .regular {
            ZStack {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                content
                    .scrollContentBackground(.hidden)
                    .frame(maxWidth: maxWidth)
                    .frame(maxWidth: .infinity)
            }
        } else {
            content
        }
    }
}

extension View {
    /// Ограничивает ширину List/Form на iPad, сохраняя системный grouped-фон.
    func rmReadableListWidth(_ maxWidth: CGFloat = RmAdaptive.readableWidth) -> some View {
        modifier(RmReadableListModifier(maxWidth: maxWidth))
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
        HStack(alignment: .center, spacing: 8) {
            Text(title)
                .font(rmFont(20, .heavy))
                .foregroundColor(rmText)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let actionTitle = actionTitle {
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(rmAccentText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Status views

enum LoadingEasterEgg {
    private static var loadingCount = 0

    /// Every tenth loading view shows a spinning cat instead of the usual spinner.
    static func shouldShowCat() -> Bool {
        loadingCount += 1
        return loadingCount % 10 == 0
    }
}

struct LoadingView: View {
    var text: String = "Загрузка…"
    @State private var showCat: Bool?
    @State private var catSpin = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            if showCat == true {
                Image("LoadingCat")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 58, height: 58)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(rmAccentFill, lineWidth: 2))
                    .rotationEffect(.degrees(catSpin && !reduceMotion ? 360 : 0))
                    .animation(
                        reduceMotion ? nil : .linear(duration: 0.9).repeatForever(autoreverses: false),
                        value: catSpin
                    )
                    .onAppear { catSpin = true }
                    .accessibilityHidden(true)
            } else {
                ProgressView()
                    .tint(rmAccentText)
            }
            Text(text)
                .font(.subheadline)
                .foregroundColor(rmTextSub)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .onAppear {
            if showCat == nil {
                showCat = LoadingEasterEgg.shouldShowCat()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct EmptyStateView: View {
    let title: String
    var subtitle: String? = nil
    var systemImage: String = "radio"

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .semibold))
                .foregroundColor(rmAccentText)
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(rmFieldFill))
                .accessibilityHidden(true)
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundColor(rmText)
                .multilineTextAlignment(.center)
            if let subtitle = subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundColor(rmTextSub)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .accessibilityElement(children: .combine)
    }
}

struct ErrorBannerView: View {
    let message: String?

    var body: some View {
        if let message = message, !message.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(rmLiveText)
                    .accessibilityHidden(true)
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(rmLiveText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(rmLive.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(rmLive.opacity(0.28), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Ошибка: \(message)")
        }
    }
}

struct SuccessBannerView: View {
    let message: String?

    var body: some View {
        if let message = message, !message.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(rmGreen)
                    .accessibilityHidden(true)
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(rmGreen)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(rmGreen.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(rmGreen.opacity(0.28), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Готово: \(message)")
        }
    }
}

// MARK: - Helpers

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
