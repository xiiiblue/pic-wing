import PicWingCore
import Foundation
import UserNotifications

@MainActor
final class NotificationService: ObservableObject {
    static let shared = NotificationService()
    @Published private(set) var status = L("首次发送上传结果时会请求通知权限。")

    private init() {}

    private var isAvailable: Bool {
        RunProfile.current == .production && Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    @discardableResult
    func refresh() async -> UNAuthorizationStatus {
        guard isAvailable else {
            status = L("请使用打包的PicWing.app接收通知。")
            return .denied
        }
        let authorization = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        switch authorization {
        case .denied: status = L("通知已关闭。可在系统设置的「通知」中开启。")
        case .notDetermined: status = L("首次发送上传结果时会请求通知权限。")
        default: status = L("已允许发送上传结果和错误提醒。")
        }
        return authorization
    }

    func send(title: String, body: String) {
        guard isAvailable else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            do {
                let authorization = await refresh()
                guard authorization != .denied else { return }
                if authorization == .notDetermined {
                    let allowed = try await center.requestAuthorization(options: [.alert, .sound])
                    await refresh()
                    guard allowed else { return }
                }
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.sound = .default
                try await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
            } catch {
                status = L("无法发送通知。%@", error.localizedDescription)
            }
        }
    }
}
