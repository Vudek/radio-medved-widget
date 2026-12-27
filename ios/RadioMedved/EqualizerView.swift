import SwiftUI

struct EqualizerView: View {
    @EnvironmentObject private var equalizer: EqualizerStore
    @EnvironmentObject private var player: AudioPlayer
    let onBack: () -> Void

    private var settings: EqualizerSettings { equalizer.settings }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ScreenHeader(title: "Эквалайзер", subtitle: "10-полосный DSP", onBack: onBack) {
                    SecondaryPillButton(title: "Сброс", icon: "arrow.counterclockwise") {
                        equalizer.reset()
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 12) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.black)
                            .frame(width: 46, height: 46)
                            .background(RoundedRectangle(cornerRadius: 14).fill(rmOrangeGradient))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(settings.enabled ? "Эквалайзер включён" : "Эквалайзер выключен")
                                .font(rmFont(17, .heavy))
                                .foregroundColor(.white)
                            Text("Обработка звука в реальном времени для эфира, подкастов и превью")
                                .font(rmFont(11, .regular))
                                .foregroundColor(rmTextSub)
                                .lineSpacing(1)
                        }
                        Spacer(minLength: 4)
                        Toggle("", isOn: Binding(
                            get: { settings.enabled },
                            set: { equalizer.setEnabled($0) }
                        ))
                        .labelsHidden()
                        .tint(rmOrange)
                    }
                    if let current = player.current {
                        HStack(spacing: 7) {
                            Circle()
                                .fill(player.isPlaying ? rmOrange : rmTextSub)
                                .frame(width: 6, height: 6)
                            Text(player.isPlaying
                                 ? "Сейчас играет: \(current.kind == .live && !player.metadataTitle.isEmpty ? player.metadataTitle : current.title)"
                                 : "Плеер на паузе")
                                .font(rmFont(11, .regular))
                                .foregroundColor(rmTextSub)
                                .lineLimit(1)
                        }
                    }
                }
                .glassCard(padding: 16)
                .padding(.horizontal, 16)

                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(title: "Пресеты")
                        .padding(.horizontal, 16)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(eqPresets) { preset in
                                let selected = settings.preset == preset.name &&
                                    settings.gains == preset.gains &&
                                    abs(settings.preampDb - preset.preampDb) < 0.01
                                ChipButton(title: preset.name, selected: selected) {
                                    equalizer.applyPreset(preset)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                    if settings.preset == "Custom" {
                        Text("Пользовательская настройка")
                            .font(rmFont(11, .bold))
                            .foregroundColor(rmOrange)
                            .padding(.horizontal, 20)
                    }
                }
                .padding(.top, 18)

                VStack(spacing: 10) {
                    HStack(spacing: 0) {
                        ForEach(0..<eqBandLabels.count, id: \.self) { index in
                            let label = eqBandLabels[index]
                            let gain = settings.gains.indices.contains(index) ? settings.gains[index] : 0
                            VStack(spacing: 4) {
                                Text(formatDb(gain))
                                    .font(rmFont(9, .bold))
                                    .foregroundColor(abs(gain) > 0.05 ? rmOrange : rmTextSub)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                VerticalEqSlider(
                                    value: gain,
                                    range: eqMinDb...eqMaxDb
                                ) { value in
                                    equalizer.setBand(index, value: value)
                                }
                                .frame(height: 176)
                                Text(label)
                                    .font(rmFont(9, .semibold))
                                    .foregroundColor(rmTextSub)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    HStack(spacing: 8) {
                        Text("Предусилитель")
                            .font(rmFont(11, .semibold))
                            .foregroundColor(rmTextSub)
                        Slider(
                            value: Binding(
                                get: { Double(settings.preampDb) },
                                set: { equalizer.setPreamp(Float($0)) }
                            ),
                            in: Double(eqPreampMinDb)...Double(eqPreampMaxDb)
                        )
                        .tint(rmOrange)
                        Text(formatDb(settings.preampDb))
                            .font(rmFont(11, .bold))
                            .foregroundColor(.white)
                            .frame(width: 42, alignment: .trailing)
                    }
                    .padding(.horizontal, 6)
                }
                .glassCard(padding: 10)
                .padding(.horizontal, 12)
                .padding(.top, 16)

                Text("Полосы: 32 / 64 / 125 / 250 / 500 / 1000 / 2000 / 4000 / 8000 / 16000 Гц. Настройки сохраняются на устройстве и применяются ко всем аудиопотокам приложения.")
                    .font(rmFont(10, .regular))
                    .foregroundColor(rmTextSub.opacity(0.75))
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
    }
}

private func formatDb(_ value: Float) -> String {
    let rounded = abs(value) < 0.05 ? 0 : value
    return String(format: "%+.1f", rounded)
}

struct VerticalEqSlider: View {
    let value: Float
    let range: ClosedRange<Float>
    let onChange: (Float) -> Void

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
                    .fill(Color.white.opacity(0.12))
                    .frame(width: 5, height: usable)
                    .position(x: proxy.size.width / 2, y: 8 + usable / 2)
                Capsule()
                    .fill(rmOrange)
                    .frame(width: 5, height: max(bottom - top, 1))
                    .position(x: proxy.size.width / 2, y: (top + bottom) / 2)
                Circle()
                    .fill(rmOrange)
                    .frame(width: 14, height: 14)
                    .overlay(Circle().fill(Color.black.opacity(0.55)).frame(width: 5, height: 5))
                    .position(x: proxy.size.width / 2, y: y)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        let ratio = 1 - min(max((gesture.location.y - 8) / usable, 0), 1)
                        let span = range.upperBound - range.lowerBound
                        onChange(range.lowerBound + Float(ratio) * span)
                    }
            )
        }
    }
}
