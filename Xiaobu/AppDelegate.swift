import UIKit
import UserNotifications

@main
final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static var current: AppDelegate { UIApplication.shared.delegate as! AppDelegate }
    weak var home: PhoneController?
    private var waiting: [String: Any]?
    private var lastTap: (String, Date)?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func applicationSignificantTimeChange(_ application: UIApplication) {
        home?.resume()
    }

    func handle(_ response: UNNotificationResponse, completion: (() -> Void)? = nil) {
        let request = response.notification.request
        let info = request.content.userInfo
        guard let id = info["id"] as? String, let stamp = info["stamp"] as? String else {
            completion?()
            return
        }

        if response.actionIdentifier == ReminderCenter.actionSnooze || response.actionIdentifier == ReminderCenter.actionSkip {
            let snooze = response.actionIdentifier == ReminderCenter.actionSnooze
            let updated = LocalStore.shared.applyPlanActionSync(id: id, stamp: stamp, snooze: snooze)
            Task { @MainActor in
                if let updated {
                    await ReminderCenter.shared.applyAndReconcile(updated)
                    self.home?.syncFromDisk(alerts: updated)
                }
                completion?()
            }
            return
        }

        defer { completion?() }
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier
                || response.actionIdentifier == ReminderCenter.actionStart else { return }
        if let lastTap, lastTap.0 == request.identifier,
           Date().timeIntervalSince(lastTap.1) < 2 { return }
        lastTap = (request.identifier, Date())
        waiting = ["kind": "open", "id": id, "stamp": stamp]
        sendIfReady()
    }

    func handleWidgetURL(_ url: URL) {
        guard url.scheme == "xiaobu", url.host == "widget" else { return }
        let rawId = url.pathComponents.dropFirst().first ?? ""
        let id = rawId == "_" ? "" : rawId
        waiting = ["kind": "card", "id": id]
        sendIfReady()
    }

    func sendIfReady() {
        if let home, home.ready, var message = waiting {
            waiting = nil
            let snap = LocalStore.shared.readSync()
            if !snap.seed.isEmpty && snap.seed != "!" {
                message["seed"] = snap.seed
            }
            home.emit(message)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        DispatchQueue.main.async {
            self.handle(response, completion: completionHandler)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let scene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: scene)
        let home = PhoneController()
        AppDelegate.current.home = home
        window.rootViewController = home
        self.window = window
        window.makeKeyAndVisible()
        if let response = connectionOptions.notificationResponse {
            AppDelegate.current.handle(response)
        }
        if let url = connectionOptions.urlContexts.first?.url {
            AppDelegate.current.handleWidgetURL(url)
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let url = URLContexts.first?.url {
            AppDelegate.current.handleWidgetURL(url)
        }
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        (window?.rootViewController as? PhoneController)?.resume()
    }
}
