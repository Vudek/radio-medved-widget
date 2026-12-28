import SwiftUI
import AppKit
import AVKit

/// Системная кнопка выбора аудиомаршрута AirPlay/Bluetooth для этого Mac.
/// `AVRoutePickerView` доступен на macOS 10.15+ (deployment target 13.0),
/// поэтому @available-проверки не нужны. Свойства `prioritizesVideoDevices`
/// и `tintColor` есть только на iOS/tvOS — на macOS их не задаём.
struct AirPlayRoutePickerView: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.isRoutePickerButtonBordered = true
        picker.setAccessibilityLabel("AirPlay и Bluetooth")
        picker.toolTip = "Выбрать системный вывод звука (AirPlay или Bluetooth) для этого Mac"
        return picker
    }

    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {
        // Кнопка сама обновляет состояние активного системного маршрута;
        // ручных параметров для синхронизации нет.
    }
}
