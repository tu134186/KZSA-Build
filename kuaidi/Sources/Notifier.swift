import Foundation
import UserNotifications

/// App 侧通知封装：走系统本地通知通道，横幅/声音/震动由系统通知设置决定
enum Notifier {
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    static func post(id: String, title: String, body: String, timeSensitive: Bool = true) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        if #available(iOS 15.0, *) {
            if timeSensitive { c.interruptionLevel = .timeSensitive }
        }
        let req = UNNotificationRequest(identifier: id, content: c, trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }

    static func newPackage(_ p: Package) {
        post(id: "new-" + p.id, title: "新快递 " + p.code,
             body: "\(p.carrier) · \(p.site)")
    }

    static func reminder(_ p: Package, stage: Int) {
        post(id: "rem-\(stage)-" + p.id, title: reminderTitle(p),
             body: reminderBody(p, stage), timeSensitive: stage >= 48)
    }
}