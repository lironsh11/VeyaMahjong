// Local notification bridge for LiShi Mahjong (iOS UNUserNotificationCenter).
// Exposed to native/notifications/ios/godot/lishi_notifications.mm via @_cdecl.

import Foundation
import StoreKit
import UIKit
import UserNotifications

public typealias LiShiNotificationsCallback = @convention(c) (Bool) -> Void

private var gNotifPermissionCallback: LiShiNotificationsCallback?

private func cString(_ p: UnsafePointer<CChar>?) -> String {
    guard let p = p else { return "" }
    return String(cString: p)
}

@_cdecl("lishi_notif_set_permission_callback")
public func lishi_notif_set_permission_callback(_ cb: LiShiNotificationsCallback?) {
    gNotifPermissionCallback = cb
}

@_cdecl("lishi_notif_request_permission")
public func lishi_notif_request_permission() {
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
        DispatchQueue.main.async {
            gNotifPermissionCallback?(granted)
        }
    }
}

@_cdecl("lishi_notif_schedule")
public func lishi_notif_schedule(
    _ id: Int32,
    _ tag: UnsafePointer<CChar>?,
    _ delaySec: Int32,
    _ title: UnsafePointer<CChar>?,
    _ body: UnsafePointer<CChar>?
) {
    guard delaySec > 0 else { return }
    let content = UNMutableNotificationContent()
    content.title = cString(title)
    content.body = cString(body)
    content.sound = .default

    let tagStr = cString(tag)
    let identifier = tagStr.isEmpty ? "lishi_\(id)" : "lishi_\(tagStr)_\(id)"
    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(delaySec), repeats: false)
    let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
}

@_cdecl("lishi_notif_cancel_all")
public func lishi_notif_cancel_all() {
    let center = UNUserNotificationCenter.current()
    center.removeAllPendingNotificationRequests()
    center.removeAllDeliveredNotifications()
}

@_cdecl("lishi_notif_request_review")
public func lishi_notif_request_review() -> Bool {
    DispatchQueue.main.async {
        if let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            SKStoreReviewController.requestReview(in: scene)
        }
    }
    return true
}
