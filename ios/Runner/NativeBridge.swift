import Flutter
import ReplayKit
import UIKit
import UserNotifications

/// Flutter ile yerel taraf arasındaki kanal. Yöntem adları Android'deki MainActivity ile aynıdır.
final class NativeBridge: NSObject, FlutterStreamHandler {
    static let shared = NativeBridge()
    private var shift: ShiftManager { .shared }

    func register(_ messenger: FlutterBinaryMessenger) {
        FlutterMethodChannel(name: "greenfare/native", binaryMessenger: messenger).setMethodCallHandler(onCall)
        FlutterEventChannel(name: "greenfare/events", binaryMessenger: messenger).setStreamHandler(self)
    }
    func onListen(withArguments a: Any?, eventSink sink: @escaping FlutterEventSink) -> FlutterError? {
        shift.onChange = { DispatchQueue.main.async { sink("changed") } }
        return nil
    }
    func onCancel(withArguments a: Any?) -> FlutterError? { shift.onChange = nil; return nil }

    private func onCall(_ c: FlutterMethodCall, _ r: @escaping FlutterResult) {
        switch c.method {
        case "setConfig": shift.saveConfig(c.arguments as? String ?? "{}"); r(nil)
        case "drain": r(shift.drain())
        case "ack": shift.ack(); r(nil)
        case "shift": r(shift.shiftJSON)
        case "startShift": shift.start(); r(true)
        case "stopShift": shift.stop(); r(nil)
        case "pickBroadcast": r(pickBroadcast())
        case "openHud": HudWindow.shared.open(); r(nil)
        case "practice": r(shift.runPractice(c.arguments as? [String] ?? []))
        case "deleteShots": shift.deleteShots(); r(nil)
        case "resetHud": r(nil)
        case "request":
            if c.arguments as? String == "location" {
                // Daha önce reddedilmiş ya da "Tam Konum" kapalıysa pencere bir daha açılmaz; ayara gidilir.
                if shift.locationAsked, let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } else { shift.requestLocation() }
                r(nil)
            }
            else { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in DispatchQueue.main.async { r(nil) } } }
        case "open":
            if let u = URL(string: c.arguments as? String == "notifications" ? UIApplication.openNotificationSettingsURLString : UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            r(nil)
        case "health":
            UNUserNotificationCenter.current().getNotificationSettings { n in
                DispatchQueue.main.async {
                    r(["platform": "ios", "sdk": UIDevice.current.systemVersion, "device": UIDevice.current.model,
                       "captureRunning": self.shift.readerRunning, "notifications": n.authorizationStatus == .authorized, "notificationsAsked": n.authorizationStatus != .notDetermined,
                       "location": self.shift.locationGranted, "locationAsked": self.shift.locationAsked, "hudSupported": HudWindow.supported, "hudShowing": HudWindow.shared.isShowing,
                       "shift": self.shift.shift != nil, "lastOffer": Int(self.shift.lastOffer),
                       "lowPower": ProcessInfo.processInfo.isLowPowerModeEnabled] as [String: Any])
                }
            }
        default: r(FlutterMethodNotImplemented)
        }
    }

    /// Apple yayını yalnız kendi düğmesiyle başlatır; o düğmeye uygulama içinden basılır, son onayı sistem ekranında sürücü verir.
    private func pickBroadcast() -> Bool {
        guard let w = shift.window else { return false }
        let p = RPSystemBroadcastPickerView(frame: CGRect(x: -100, y: -100, width: 44, height: 44))
        p.preferredExtension = (Bundle.main.bundleIdentifier ?? "") + ".broadcast"
        p.showsMicrophoneButton = false
        w.addSubview(p)
        let b = p.subviews.compactMap { $0 as? UIButton }.first
        b?.sendActions(for: .touchUpInside)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { p.removeFromSuperview() }
        return b != nil
    }
}
