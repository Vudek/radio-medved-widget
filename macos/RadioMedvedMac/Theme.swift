import SwiftUI
import AppKit
import CoreText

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

private func rmHexNSColor(_ hex: String) -> NSColor {
    var value = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    if value.hasPrefix("#") { value.removeFirst() }
    guard value.count == 6, let int = UInt64(value, radix: 16) else {
        return .labelColor
    }
    return NSColor(
        srgbRed: CGFloat((int >> 16) & 0xFF) / 255.0,
        green: CGFloat((int >> 8) & 0xFF) / 255.0,
        blue: CGFloat(int & 0xFF) / 255.0,
        alpha: 1
    )
}

/// Динамический цвет macOS: следует системной светлой/тёмной теме и
/// Increase Contrast (NSWorkspace.accessibilityDisplayShouldIncreaseContrast).
/// Значения совпадают с токенами iOS-приложения из ios/RadioMedved/Theme.swift.
private func rmDynamicColor(
    light: String,
    dark: String,
    lightHigh: String? = nil,
    darkHigh: String? = nil
) -> Color {
    let lightColor = rmHexNSColor(light)
    let darkColor = rmHexNSColor(dark)
    let lightHighColor = lightHigh.map(rmHexNSColor) ?? lightColor
    let darkHighColor = darkHigh.map(rmHexNSColor) ?? darkColor
    let provider = NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let increased = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        if isDark {
            return increased ? darkHighColor : darkColor
        }
        return increased ? lightHighColor : lightColor
    }
    return Color(nsColor: provider)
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
// На macOS нет UIColor.separator/.tertiarySystemFill, поэтому границы и
// заливки полей заданы явными адаптивными парами (с усилением контраста).
let rmBorder = rmDynamicColor(
    light: "#D1D1D6", dark: "#3A3A3C",
    lightHigh: "#8E8E93", darkHigh: "#636366"
)
let rmFieldFill = rmDynamicColor(
    light: "#E9E9EF", dark: "#2C2C2E",
    lightHigh: "#D1D1D6", darkHigh: "#3A3A3C"
)
// Выбранный сегмент RmSegmentedControl: белый в светлой теме и заметно
// приподнятый серый в тёмной, чтобы состояние читалось не только цветом текста.
let rmSegmentSelected = rmDynamicColor(
    light: "#FFFFFF", dark: "#5A5A5F",
    lightHigh: "#FFFFFF", darkHigh: "#737378"
)

// MARK: - Metrics

enum RmMetrics {
    /// Минимальная зона нажатия — 44×44 pt, как на iOS.
    static let touch: CGFloat = 44
    static let primaryButtonHeight: CGFloat = 50
    static let cardRadius: CGFloat = 20
    static let tileRadius: CGFloat = 16
    static let screenPadding: CGFloat = 16
    static let widgetDefaultWidth: CGFloat = 404
    static let widgetDefaultHeight: CGFloat = 700
    static let widgetMinWidth: CGFloat = 360
    static let widgetMinHeight: CGFloat = 560
    static let trafficLightInset: CGFloat = 64
}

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
/// Sizes never fall below Apple's 11 pt minimum and scale with Dynamic Type.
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

/// Роли системного текста (San Francisco). На macOS системные стили меньше
/// iOS-шных (body 13 pt вместо 17 pt), поэтому для компактного виджета
/// зафиксированы iOS-соразмерные базовые размеры: интерфейс выглядит как
/// iPhone-приложение, а масштаб следует окружению dynamicTypeSize.
enum RmTextStyle {
    case body
    case headline
    case subheadline
    case footnote
    case caption
    case caption2
    case title3
    case title2
    case title

    var baseSize: CGFloat {
        switch self {
        case .body: return 15.5
        case .headline: return 15.5
        case .subheadline: return 13.5
        case .footnote: return 12
        case .caption: return 11.5
        case .caption2: return 11
        case .title3: return 18
        case .title2: return 22
        case .title: return 26
        }
    }

    var baseWeight: Font.Weight {
        switch self {
        case .headline: return .semibold
        case .title3: return .semibold
        case .title2, .title: return .bold
        default: return .regular
        }
    }
}

private struct RmTextModifier: ViewModifier {
    let style: RmTextStyle
    let weight: Font.Weight?
    let monospacedDigits: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        var font = Font.system(size: max(11, style.baseSize * scale), weight: weight ?? style.baseWeight)
        if monospacedDigits {
            font = font.monospacedDigit()
        }
        return content.font(font)
    }

    private var scale: CGFloat {
        switch dynamicTypeSize {
        case .xSmall: return 0.88
        case .small: return 0.92
        case .medium: return 0.96
        case .large: return 1.0
        case .xLarge: return 1.06
        case .xxLarge: return 1.12
        case .xxxLarge: return 1.18
        case .accessibility1: return 1.3
        case .accessibility2: return 1.45
        case .accessibility3: return 1.6
        case .accessibility4: return 1.75
        case .accessibility5: return 1.9
        @unknown default: return 1.0
        }
    }
}

extension View {
    /// Системный шрифт в iOS-соразмерной роли с поддержкой dynamicTypeSize.
    func rmTypography(_ style: RmTextStyle, weight: Font.Weight? = nil, monospacedDigits: Bool = false) -> some View {
        modifier(RmTextModifier(style: style, weight: weight, monospacedDigits: monospacedDigits))
    }

    /// Поле ввода в стиле карточек iOS: скруглённая подложка, граница, 44 pt.
    func rmField(cornerRadius: CGFloat = 12, minHeight: CGFloat = 44) -> some View {
        modifier(RmFieldModifier(cornerRadius: cornerRadius, minHeight: minHeight))
    }
}

private struct RmFieldModifier: ViewModifier {
    let cornerRadius: CGFloat
    let minHeight: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: minHeight, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(rmFieldFill))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).stroke(rmBorder, lineWidth: 1))
    }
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

// MARK: - Fonts

enum RmFonts {
    private static var registered = false

    /// Регистрирует Figtree из Resources бандла (на macOS шрифты можно
    /// подключить и через ATSApplicationFontsPath, но явная регистрация
    /// надёжнее работает при запуске из DerivedData и из ad-hoc .app).
    static func register() {
        guard !registered else { return }
        registered = true
        for name in ["Figtree", "Figtree-Italic"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

// MARK: - Haptics

enum RmHapticStyle {
    case light
    case medium
    case heavy
}

/// На macOS нет UIFeedbackGenerator: используем Force Touch-отклик трекпада
/// через NSHapticFeedbackManager (на обычной клавиатуре/мыши он безвреден).
@MainActor
enum RmHaptics {
    static func selection() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    static func impact(_ style: RmHapticStyle = .light) {
        switch style {
        case .light:
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        case .medium, .heavy:
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    static func success() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }

    static func error() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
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

/// Карточка-список: строки внутри разделяются RmDivider.
struct RmListCard<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(rmBgElev)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(rmBorder, lineWidth: 1)
        )
    }
}

struct RmDivider: View {
    var leading: CGFloat = 0

    var body: some View {
        Rectangle()
            .fill(rmBorder)
            .frame(height: 1)
            .padding(.leading, leading)
            .accessibilityHidden(true)
    }
}

struct RmGroupHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .rmTypography(.subheadline, weight: .semibold)
            .foregroundColor(rmTextSub)
            .padding(.leading, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

struct RmFootnote: View {
    let text: String

    var body: some View {
        Text(text)
            .rmTypography(.footnote)
            .foregroundColor(rmTextSub)
            .lineSpacing(1)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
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
        .help(accessibilityLabel)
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
                        .font(.system(size: 14, weight: .bold))
                }
                Text(isLoading ? (loadingTitle ?? title) : title)
                    .rmTypography(.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .foregroundColor(isEnabled ? rmOnAccent : rmTextSub)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: RmMetrics.primaryButtonHeight)
            .background(
                Capsule().fill(isEnabled ? rmAccentFill : rmFieldFill)
            )
            .contentShape(Capsule())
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
    /// false — кнопка сжимается по содержимому (например, «Превью» рядом с «В избранное»).
    var expands: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isLoading {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: rmText))
                        .scaleEffect(0.75)
                } else if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                }
                Text(isLoading ? (loadingTitle ?? title) : title)
                    .rmTypography(.subheadline, weight: .semibold)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.85)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundColor(isEnabled ? rmText : rmTextSub)
            .padding(.horizontal, 12)
            .frame(maxWidth: expands ? .infinity : nil, minHeight: RmMetrics.touch)
            .background(
                Capsule().fill(isEnabled ? rmFieldFill : rmFieldFill.opacity(0.6))
            )
            .overlay(
                Capsule().stroke(rmBorder, lineWidth: 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(ScaleButtonStyle())
        .disabled(!isEnabled || isLoading)
        .accessibilityLabel(isLoading ? (loadingTitle ?? title) : title)
    }
}

struct ChipButton: View {
    let title: String
    let selected: Bool
    /// false — чип сжимается по тексту (горизонтальный ряд станций в плеере).
    var expands: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .rmTypography(.subheadline, weight: .semibold)
                .foregroundColor(selected ? rmOnAccent : rmText)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 14)
                .frame(maxWidth: expands ? .infinity : nil, minHeight: RmMetrics.touch)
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

// MARK: - Segmented control & menus

struct RmSegment: Identifiable, Equatable {
    let id: String
    let title: String
}

/// Сегментированный переключатель в стиле iOS: высокие зоны нажатия (44 pt),
/// выбранный сегмент читается по контрастной подложке и полужирному тексту.
struct RmSegmentedControl: View {
    let segments: [RmSegment]
    let selection: String
    let onSelect: (String) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(segments) { segment in
                let selected = segment.id == selection
                Button {
                    onSelect(segment.id)
                    RmHaptics.selection()
                } label: {
                    Text(segment.title)
                        .rmTypography(.subheadline, weight: .semibold)
                        .foregroundColor(selected ? rmText : rmTextSub)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(selected ? rmSegmentSelected : Color.clear)
                                .shadow(color: selected ? Color.black.opacity(0.14) : Color.clear, radius: 2, x: 0, y: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(segment.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .frame(minHeight: RmMetrics.touch)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(rmFieldFill))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(rmBorder, lineWidth: 1))
    }
}

struct ChannelSegmentedPicker: View {
    @EnvironmentObject private var model: AppModel
    @Binding var channelId: String

    private var options: [Channel] {
        model.channels.isEmpty ? Channel.fallback : model.channels
    }

    var body: some View {
        RmSegmentedControl(
            segments: options.map { RmSegment(id: $0.id, title: $0.displayName) },
            selection: channelId,
            onSelect: { channelId = $0 }
        )
        .accessibilityLabel("Канал")
    }
}

struct RmMenuOption: Identifiable, Equatable {
    let id: String
    let title: String
}

/// Компактное текстовое меню в фирменном оранжевом цвете (качество, пресет,
/// час истории). Использует системный NSMenu macOS, поэтому доступно с
/// клавиатуры и VoiceOver.
struct RmMenuPicker: View {
    let title: String
    let value: String
    let options: [RmMenuOption]
    var showsTitle: Bool = true
    var tint: Color = rmAccentText
    let onSelect: (String) -> Void

    private var displayValue: String {
        options.first(where: { $0.id == value })?.title ?? value
    }

    var body: some View {
        Menu {
            ForEach(options) { option in
                Button {
                    onSelect(option.id)
                } label: {
                    if option.id == value {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                if showsTitle {
                    Text("\(title):")
                        .rmTypography(.subheadline, weight: .semibold)
                        .foregroundColor(tint)
                }
                Text(displayValue)
                    .rmTypography(.subheadline, weight: .semibold)
                    .foregroundColor(tint)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(tint)
            }
            .frame(minHeight: RmMetrics.touch)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(title)
        .accessibilityValue(displayValue)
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
                HStack(spacing: 10) {
                    if let leading = leading {
                        leading.frame(minWidth: 28)
                    }
                    CoverArt(url: coverURL, cornerRadius: 10)
                        .frame(width: 46, height: 46)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title.isEmpty ? "Без названия" : title)
                            .rmTypography(.body, weight: .semibold)
                            .foregroundColor(rmText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Text(subtitle)
                            .rmTypography(.subheadline)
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
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(rmTextMuted)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 4)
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
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let actionTitle = actionTitle {
                Button(actionTitle, action: action)
                    .rmTypography(.subheadline, weight: .semibold)
                    .foregroundColor(rmAccentText)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Search field

struct RmSearchField: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(rmTextSub)
                .padding(.leading, 6)
                .accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .rmTypography(.body)
                .foregroundColor(rmText)
                .frame(minHeight: 44)
                .accessibilityLabel(placeholder)
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(rmTextSub)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Очистить поиск")
                .help("Очистить поиск")
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, text.isEmpty ? 10 : 0)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(rmFieldFill))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(rmBorder, lineWidth: 1))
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
                .rmTypography(.subheadline)
                .foregroundColor(rmTextSub)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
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
                .font(.system(size: 24, weight: .semibold))
                .foregroundColor(rmAccentText)
                .frame(width: 60, height: 60)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(rmFieldFill))
                .accessibilityHidden(true)
            Text(title)
                .rmTypography(.title3)
                .foregroundColor(rmText)
                .multilineTextAlignment(.center)
            if let subtitle = subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .rmTypography(.subheadline)
                    .foregroundColor(rmTextSub)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 18)
        .padding(.vertical, 20)
        .accessibilityElement(children: .combine)
    }
}

struct ErrorBannerView: View {
    let message: String?

    var body: some View {
        if let message = message, !message.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(rmLiveText)
                    .accessibilityHidden(true)
                Text(message)
                    .rmTypography(.subheadline, weight: .medium)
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
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(rmGreen)
                    .accessibilityHidden(true)
                Text(message)
                    .rmTypography(.subheadline, weight: .medium)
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
    _ = NSWorkspace.shared.open(url)
}

@MainActor
func rmCopyToPasteboard(_ string: String) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    _ = pasteboard.setString(string, forType: .string)
}

/// Голосовое объявление для VoiceOver (аналог UIAccessibility.post на iOS).
@MainActor
func rmAnnounce(_ message: String) {
    NSAccessibility.post(
        element: NSApp as Any,
        notification: .announcementRequested,
        userInfo: [
            .announcement: message,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ]
    )
}

/// Пережимает выбранное фото профиля в JPEG перед загрузкой на сайт.
func rmJPEGData(from image: NSImage, compression: CGFloat = 0.86) -> Data? {
    guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
    return rep.representation(using: .jpeg, properties: [.compressionFactor: compression])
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
