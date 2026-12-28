import SwiftUI
import AppKit

@main
struct RadioMedvedMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    init() {
        RmFonts.register()
    }

    var body: some Scene {
        // Единственное компактное окно-виджет: скрытый заголовок, старт в
        // правом верхнем углу экрана, изменить размер можно от 360×560.
        Window("Radio Medved", id: "widget") {
            RootView()
                .environmentObject(model)
                .environmentObject(model.player)
                .environmentObject(model.equalizer)
                .environmentObject(model.lanSync)
                .frame(
                    minWidth: RmMetrics.widgetMinWidth,
                    idealWidth: RmMetrics.widgetDefaultWidth,
                    minHeight: RmMetrics.widgetMinHeight,
                    idealHeight: RmMetrics.widgetDefaultHeight
                )
        }
        .defaultSize(width: RmMetrics.widgetDefaultWidth, height: RmMetrics.widgetDefaultHeight)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands { RadioMedvedCommands(model: model) }

        // Иконка в строке состояния: управление эфиром без открытия окна.
        MenuBarExtra {
            MenuBarContent()
                .environmentObject(model)
                .environmentObject(model.lanSync)
        } label: {
            Image(systemName: "radio.fill")
        }
        .menuBarExtraStyle(.menu)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        RmFonts.register()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Закрытие виджета не завершает приложение: оно остаётся в строке состояния.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

// MARK: - Menu commands

struct RadioMedvedCommands: Commands {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Открыть виджет") {
                showWidget(nil)
            }
            .keyboardShortcut("0", modifiers: [.command])
        }
        CommandMenu("Эфир") {
            Button(model.player.isPlaying ? "Пауза" : "Слушать эфир") {
                model.player.togglePlayPause()
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            Divider()
            Button("Radio Medved") {
                model.switchToStation("medved")
            }
            Button("Zoomer Radio") {
                model.switchToStation("zoomer")
            }
            Divider()
            Button("Плеер") {
                showWidget(.player)
            }
            .keyboardShortcut("1", modifiers: [.command])
            Button("Эквалайзер") {
                showWidget(.equalizer)
            }
            .keyboardShortcut("e", modifiers: [.command, .option])
            Toggle("Поверх всех окон", isOn: $model.alwaysOnTop)
                .keyboardShortcut("t", modifiers: [.command, .shift])
            Divider()
            Button("О проекте") {
                showWidget(.about)
            }
        }
    }

    private func showWidget(_ section: PendingSection?) {
        openWindow(id: "widget")
        if let section = section {
            model.requestSection(section)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - Menu bar extra

struct MenuBarContent: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var lan: LanSyncService
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let current = model.player.current {
            Text(displayTitle(current))
            Text(displayArtist(current))
        } else {
            Text("Эфир не запущен")
        }
        Divider()
        Button(model.player.isPlaying ? "Пауза" : "Слушать эфир") {
            model.player.togglePlayPause()
        }
        ForEach(model.channels) { channel in
            Button {
                model.switchToStation(channel.id)
            } label: {
                if isCurrentChannel(channel.id) {
                    Label(channel.displayName, systemImage: "checkmark")
                } else {
                    Text(channel.displayName)
                }
            }
        }
        Divider()
        Menu {
            Button {
                lan.selectActiveDevice(lan.deviceId)
            } label: {
                if lan.activeDeviceId == lan.deviceId {
                    Label("Это устройство", systemImage: "checkmark")
                } else {
                    Text("Это устройство")
                }
            }
            ForEach(lan.peers) { peer in
                Button {
                    lan.selectActiveDevice(peer.id)
                } label: {
                    if lan.activeDeviceId == peer.id {
                        Label(peer.name, systemImage: "checkmark")
                    } else {
                        Text(peer.name)
                    }
                }
            }
            if lan.isActiveUnavailable {
                Divider()
                Text("Устройство недоступно")
            }
        } label: {
            Label("Устройство воспроизведения", systemImage: "hifispeaker.2")
        }
        Divider()
        Button("Открыть плеер") {
            showWidget(.player)
        }
        Button("Эквалайзер") {
            showWidget(.equalizer)
        }
        Toggle("Поверх всех окон", isOn: $model.alwaysOnTop)
        Divider()
        Text("Локальная сеть")
        if lan.peers.isEmpty {
            Text(lan.isRunning ? "  Устройства рядом не найдены" : "  Запуск…")
        } else {
            ForEach(lan.peers) { peer in
                Text("  \(peer.name)")
            }
        }
        Divider()
        Button("Выход из Radio Medved") {
            NSApp.terminate(nil)
        }
    }

    private func isCurrentChannel(_ channelId: String) -> Bool {
        model.player.current?.kind == .live && model.player.current?.channelId == channelId
    }

    private func displayTitle(_ current: PlaybackDescriptor) -> String {
        if current.kind == .live, !model.player.metadataTitle.isEmpty {
            return model.player.metadataTitle
        }
        return current.title
    }

    private func displayArtist(_ current: PlaybackDescriptor) -> String {
        if current.kind == .live, !model.player.metadataArtist.isEmpty {
            return model.player.metadataArtist
        }
        return current.artist
    }

    private func showWidget(_ section: PendingSection?) {
        openWindow(id: "widget")
        if let section = section {
            model.requestSection(section)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - Window chrome

/// Настраивает NSWindow компактного виджета: прозрачный скрытый заголовок,
/// перетаскивание за фон, уровень «поверх всех окон», старт в правом верхнем
/// углу и отсутствие вкладок. Представление не участвует в hit-testing.
struct WindowConfigurator: NSViewRepresentable {
    let alwaysOnTop: Bool

    func makeNSView(context: Context) -> WindowHostingView {
        let view = WindowHostingView()
        view.alwaysOnTop = alwaysOnTop
        return view
    }

    func updateNSView(_ nsView: WindowHostingView, context: Context) {
        nsView.apply(alwaysOnTop: alwaysOnTop)
    }

    final class WindowHostingView: NSView {
        var alwaysOnTop = false
        private var didConfigure = false
        private var didPosition = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configureWindow()
            guard let window = window, !didPosition else { return }
            didPosition = true
            Task { @MainActor [weak self, weak window] in
                // Даём SwiftUI применить defaultSize, затем ставим окно в правый верхний угол.
                try? await Task.sleep(nanoseconds: 60_000_000)
                guard let self = self, let window = window else { return }
                self.placeAtTopRight(window)
            }
        }

        func apply(alwaysOnTop: Bool) {
            self.alwaysOnTop = alwaysOnTop
            configureWindow()
        }

        private func configureWindow() {
            guard let window = window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.styleMask.insert(.fullSizeContentView)
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = true
            window.tabbingMode = .disallowed
            window.collectionBehavior.insert(.fullScreenPrimary)
            window.level = alwaysOnTop ? .floating : .normal
            if !didConfigure {
                didConfigure = true
                window.minSize = NSSize(width: RmMetrics.widgetMinWidth, height: RmMetrics.widgetMinHeight)
            }
        }

        private func placeAtTopRight(_ window: NSWindow) {
            guard let screen = window.screen ?? NSScreen.main else { return }
            let visible = screen.visibleFrame
            let size = window.frame.size
            let origin = NSPoint(
                x: visible.maxX - size.width - 24,
                y: visible.maxY - size.height - 24
            )
            window.setFrameOrigin(origin)
        }
    }
}
