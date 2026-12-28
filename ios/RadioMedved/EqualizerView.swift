import SwiftUI

struct EqualizerView: View {
    @EnvironmentObject private var equalizer: EqualizerStore
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var settings: EqualizerSettings { equalizer.settings }

    private var matchingPreset: EqualizerPreset? {
        eqPresets.first { preset in
            settings.gains == preset.gains && abs(settings.preampDb - preset.preampDb) < 0.01
        }
    }

    private var selectedPresetName: String {
        matchingPreset?.name ?? "Custom"
    }

    private var isCustom: Bool {
        matchingPreset == nil
    }

    private var presetBinding: Binding<String> {
        Binding(
            get: { selectedPresetName },
            set: { name in
                guard name != "Custom", let preset = eqPresets.first(where: { $0.name == name }) else { return }
                equalizer.applyPreset(preset)
                RmHaptics.selection()
            }
        )
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                wideContent
            } else {
                compactContent
            }
        }
        .navigationTitle("Эквалайзер")
        .navigationBarTitleDisplayMode(.large)
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { settings.enabled },
            set: { newValue in
                equalizer.setEnabled(newValue)
                RmHaptics.selection()
            }
        )
    }

    private var preampBinding: Binding<Double> {
        Binding(
            get: { Double(settings.preampDb) },
            set: { equalizer.setPreamp(Float($0)) }
        )
    }

    /// iPhone: исходный системный список секций.
    private var compactContent: some View {
        List {
            Section {
                Toggle("Эквалайзер", isOn: enabledBinding)
                    .tint(rmAccentFill)
                if let current = player.current {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "pause.circle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(player.isPlaying ? rmAccentText : rmTextSub)
                            .accessibilityHidden(true)
                        Text(nowPlayingText(current))
                            .font(.footnote)
                            .foregroundColor(rmTextSub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("Обработка звука")
            } footer: {
                Text("10-полосный эквалайзер в реальном времени для эфира, подкастов и превью. Настройки сохраняются на устройстве.")
            }

            Section {
                Picker("Пресет", selection: presetBinding) {
                    ForEach(eqPresets) { preset in
                        Text(preset.name).tag(preset.name)
                    }
                    if isCustom {
                        Text("Пользовательская настройка").tag("Custom")
                    }
                }
                .pickerStyle(.menu)
                .tint(rmAccentText)
            } header: {
                Text("Пресет")
            }

            Section {
                bandsSliders()
            } header: {
                Text("Полосы, Гц")
            } footer: {
                Text("Потяните ползунок вверх или вниз. Доступны значения от −12 до +12 дБ.")
            }

            Section {
                preampControls
            } header: {
                Text("Уровень")
            } footer: {
                Text("Уменьшите уровень, если после подъёма полос звук искажается.")
            }

            Section {
                Button {
                    equalizer.reset()
                    RmHaptics.impact(.medium)
                } label: {
                    Text("Сбросить настройки эквалайзера")
                        .foregroundColor(rmAccentText)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            } footer: {
                Text("Сброс выключит эквалайзер и вернёт пресет Flat.")
            }
        }
        .listStyle(.insetGrouped)
    }

    /// iPad: две колонки в альбомной ориентации — управление слева, широкие полосы справа.
    private var wideContent: some View {
        RmBackground {
            GeometryReader { proxy in
                let sideBySide = proxy.size.width >= 860 && !dynamicTypeSize.isAccessibilitySize
                ScrollView {
                    Group {
                        if sideBySide {
                            HStack(alignment: .top, spacing: 16) {
                                VStack(spacing: 16) {
                                    wideControlsCard
                                    widePreampCard
                                    wideResetCard
                                }
                                .frame(width: 340)
                                wideBandsCard(sliderHeight: 240)
                                    .frame(maxWidth: .infinity, alignment: .top)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 16) {
                                wideControlsCard
                                wideBandsCard(sliderHeight: 200)
                                widePreampCard
                                wideResetCard
                            }
                            .frame(maxWidth: RmAdaptive.readableWidth, alignment: .leading)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(minHeight: max(proxy.size.height - 40, 0), alignment: .center)
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                    .frame(maxWidth: RmAdaptive.contentMaxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var wideControlsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Обработка звука")
                .font(.footnote.weight(.semibold))
                .foregroundColor(rmTextSub)
            Toggle("Эквалайзер", isOn: enabledBinding)
                .tint(rmAccentFill)
            if let current = player.current {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "pause.circle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(player.isPlaying ? rmAccentText : rmTextSub)
                        .accessibilityHidden(true)
                    Text(nowPlayingText(current))
                        .font(.footnote)
                        .foregroundColor(rmTextSub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            Divider()
            HStack(spacing: 8) {
                Text("Пресет")
                    .font(.body)
                    .foregroundColor(rmText)
                    .accessibilityHidden(true)
                Spacer(minLength: 4)
                Picker("Пресет", selection: presetBinding) {
                    ForEach(eqPresets) { preset in
                        Text(preset.name).tag(preset.name)
                    }
                    if isCustom {
                        Text("Пользовательская настройка").tag("Custom")
                    }
                }
                .pickerStyle(.menu)
                .tint(rmAccentText)
                .labelsHidden()
                .accessibilityLabel("Пресет")
            }
            Text("10-полосный эквалайзер в реальном времени для эфира, подкастов и превью. Настройки сохраняются на устройстве.")
                .font(.caption)
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .rmCard(padding: 16)
    }

    private func wideBandsCard(sliderHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Полосы, Гц")
                .font(.footnote.weight(.semibold))
                .foregroundColor(rmTextSub)
            bandsSliders(sliderHeight: sliderHeight)
            Text("Потяните ползунок вверх или вниз. Доступны значения от −12 до +12 дБ.")
                .font(.caption)
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .rmCard(padding: 16)
    }

    private var widePreampCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Уровень")
                .font(.footnote.weight(.semibold))
                .foregroundColor(rmTextSub)
            preampControls
            Text("Уменьшите уровень, если после подъёма полос звук искажается.")
                .font(.caption)
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .rmCard(padding: 16)
    }

    private var preampControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Предусилитель")
                    .font(.body)
                    .foregroundColor(rmText)
                Spacer()
                Text(formatDb(settings.preampDb))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundColor(rmTextSub)
            }
            Slider(
                value: preampBinding,
                in: Double(eqPreampMinDb)...Double(eqPreampMaxDb)
            )
            .tint(rmAccentText)
            .accessibilityLabel("Предусилитель")
            .accessibilityValue(formatDb(settings.preampDb))
        }
    }

    private var wideResetCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                equalizer.reset()
                RmHaptics.impact(.medium)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.subheadline.weight(.semibold))
                    Text("Сбросить настройки эквалайзера")
                        .font(.body.weight(.semibold))
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .foregroundColor(rmAccentText)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text("Сброс выключит эквалайзер и вернёт пресет Flat.")
                .font(.caption)
                .foregroundColor(rmTextSub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .rmCard(padding: 16)
    }

    private func nowPlayingText(_ current: PlaybackDescriptor) -> String {
        if !player.isPlaying { return "Воспроизведение на паузе" }
        if current.kind == .live, !player.metadataTitle.isEmpty {
            return "Сейчас играет: \(player.metadataTitle)"
        }
        return "Сейчас играет: \(current.title)"
    }

    @ViewBuilder
    private func bandsSliders(sliderHeight: CGFloat = 176) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(0..<eqBandLabels.count, id: \.self) { index in
                        bandColumn(index, sliderHeight: sliderHeight)
                            .frame(width: 52)
                    }
                }
                .padding(.horizontal, 8)
            }
        } else {
            HStack(alignment: .top, spacing: 0) {
                ForEach(0..<eqBandLabels.count, id: \.self) { index in
                    bandColumn(index, sliderHeight: sliderHeight)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func bandColumn(_ index: Int, sliderHeight: CGFloat = 176) -> some View {
        let gain = settings.gains.indices.contains(index) ? settings.gains[index] : 0
        return VStack(spacing: 4) {
            Text(formatDb(gain))
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundColor(abs(gain) > 0.05 ? rmAccentText : rmTextSub)
                .lineLimit(1)
            VerticalEqSlider(
                value: gain,
                range: eqMinDb...eqMaxDb,
                accessibilityLabel: "\(eqBandLabels[index]) Гц"
            ) { value in
                equalizer.setBand(index, value: value)
            }
            .frame(height: sliderHeight)
            Text(eqBandLabels[index])
                .font(.caption2.weight(.medium))
                .foregroundColor(rmTextSub)
                .lineLimit(1)
        }
    }
}

private func formatDb(_ value: Float) -> String {
    let rounded = abs(value) < 0.05 ? 0 : value
    return String(format: "%+.1f", rounded)
}

struct VerticalEqSlider: View {
    let value: Float
    let range: ClosedRange<Float>
    let accessibilityLabel: String
    let onChange: (Float) -> Void

    @State private var lastSnapped: Float?
    private let step: Float = 1

    var body: some View {
        GeometryReader { proxy in
            let usable = max(proxy.size.height - 16, 1)
            let fraction = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound))
            let clamped = min(max(fraction, 0), 1)
            let y = 8 + (1 - clamped) * usable
            let zeroFraction = CGFloat((0 - range.lowerBound) / (range.upperBound - range.lowerBound))
            let zeroY = 8 + (1 - min(max(zeroFraction, 0), 1)) * usable
            let top = min(y, zeroY)
            let bottom = max(y, zeroY)
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(rmFieldFill)
                    .frame(width: 6, height: usable)
                    .position(x: proxy.size.width / 2, y: 8 + usable / 2)
                Capsule()
                    .fill(rmAccentFill)
                    .frame(width: 6, height: max(bottom - top, 1))
                    .position(x: proxy.size.width / 2, y: (top + bottom) / 2)
                Circle()
                    .fill(rmAccentFill)
                    .frame(width: 22, height: 22)
                    .overlay(
                        Circle()
                            .fill(rmBgElev)
                            .frame(width: 8, height: 8)
                    )
                    .position(x: proxy.size.width / 2, y: y)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let ratio = 1 - min(max((gesture.location.y - 8) / usable, 0), 1)
                        let raw = range.lowerBound + Float(ratio) * (range.upperBound - range.lowerBound)
                        let snapped = min(max((raw / step).rounded() * step, range.lowerBound), range.upperBound)
                        if lastSnapped != snapped {
                            lastSnapped = snapped
                            onChange(snapped)
                            RmHaptics.selection()
                        }
                    }
                    .onEnded { _ in
                        lastSnapped = nil
                    }
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(formatDb(value))
        .accessibilityAdjustableAction { direction in
            let delta: Float = 1
            var next = value
            switch direction {
            case .increment:
                next = min(range.upperBound, value + delta)
            case .decrement:
                next = max(range.lowerBound, value - delta)
            @unknown default:
                return
            }
            onChange(next)
            RmHaptics.selection()
        }
    }
}
