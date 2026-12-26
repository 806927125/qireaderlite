import Foundation
import UserNotifications

// ⭐⭐⭐⭐⭐ **每日阅读目标提醒**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 开关在「阅读统计 → 每日目标」里；打开 ⇒ 每天 20:00 一条本地通知（重复）
//   · 关掉 ⇒ 按固定 identifier 撤掉待发通知（不动别的通知）
//   · 提醒文案带上当前目标分钟数 ⇒ 改目标时重新 sync 一次
//   · 权限没给 ⇒ 什么都不排（不假装已开；下次开开关再要一次权限）

enum ReadingGoalReminder {
    static let identifier = "qireaderlite.reading.goal.reminder"
    static let hour = 20
    static let minute = 0

    static func sync(enabled: Bool, goalMinutes: Int) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard enabled else { return }
        let g = ReadingReport.goalMinutes(goalMinutes)
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "轻阅 Lite · 每日阅读"
            content.body = "今天的目标是 \(g) 分钟，还没读的话去读一会儿吧～"
            content.sound = .default
            var comps = DateComponents()
            comps.hour = hour
            comps.minute = minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
            center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        }
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}
