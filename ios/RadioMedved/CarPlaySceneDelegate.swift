import CarPlay
import UIKit

/// CarPlay-аудиосцена (только iPhone; на iPad CarPlay недоступен).
/// Список станций запускает эфир через общий AppModel и открывает
/// системный CPNowPlayingTemplate, который читает MPNowPlayingInfoCenter
/// и MPRemoteCommandCenter из AudioPlayer.
@MainActor
final class CarPlaySceneDelegate: NSObject, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?

    private struct Station {
        let id: String
        let title: String
        let detail: String
        let imageName: String
    }

    private static let stations: [Station] = [
        Station(
            id: "medved",
            title: "Радио Medved",
            detail: "Прямой эфир · AAC 320 / 128",
            imageName: "ChannelMedved"
        ),
        Station(
            id: "zoomer",
            title: "Zoomer Radio",
            detail: "Прямой эфир · AAC 320",
            imageName: "ChannelZoomer"
        ),
    ]

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController
    ) {
        self.interfaceController = interfaceController
        // Готовим общий Now Playing шаблон заранее: система может открыть его
        // сама из виджета Now Playing на панели CarPlay.
        _ = CPNowPlayingTemplate.shared
        interfaceController.setRootTemplate(
            makeRootTemplate(),
            animated: false,
            completion: nil
        )
    }

    func templateApplicationScene(
        _ templateApplicationScene: CPTemplateApplicationScene,
        didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
        self.interfaceController = nil
    }

    private func makeRootTemplate() -> CPListTemplate {
        let items: [CPListItem] = Self.stations.map { station in
            let item = CPListItem(text: station.title, detailText: station.detail)
            if let image = UIImage(named: station.imageName) {
                item.setImage(image)
            }
            let channelId = station.id
            item.handler = { [weak self] _, completion in
                Task { @MainActor [weak self] in
                    self?.playStation(channelId)
                    completion()
                }
            }
            return item
        }
        let section = CPListSection(items: items)
        let template = CPListTemplate(title: "Radio Medved", sections: [section])
        template.tabTitle = "Радио"
        template.tabImage = UIImage(systemName: "radio")
        return template
    }

    private func playStation(_ channelId: String) {
        AppModel.shared.switchToStation(channelId)
        guard let interfaceController = interfaceController else { return }
        if let top = interfaceController.topTemplate, top is CPNowPlayingTemplate {
            return
        }
        interfaceController.pushTemplate(
            CPNowPlayingTemplate.shared,
            animated: true,
            completion: nil
        )
    }
}
