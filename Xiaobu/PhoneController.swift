import UIKit
import WebKit

/// A weak message target avoids a retain cycle through WKUserContentController.
private final class PhoneBridge: NSObject, WKScriptMessageHandler {
    weak var controller: PhoneController?
    init(_ controller: PhoneController) { self.controller = controller; super.init() }
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        controller?.receive(message)
    }
}

final class PhoneController: UIViewController, WKNavigationDelegate, UIDocumentPickerDelegate {
    private let reminders = ReminderCenter.shared
    private let page = Bundle.main.url(forResource: "index", withExtension: "html")
    private var web: WKWebView?
    private var dark = false
    private var exportURL: URL?
    private var loading = false
    private var lastLoadedMod: Date?
    private(set) var ready = false

    override var preferredStatusBarStyle: UIStatusBarStyle { dark ? .lightContent : .darkContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        style("skylight")
        reminders.emit = { [weak self] value in self?.emit(value) }
        loadRecord()
    }

    private func style(_ skin: String) {
        dark = skin == "dark"
        switch skin {
        case "dark":
            view.backgroundColor = UIColor(red: 0.039, green: 0.051, blue: 0.071, alpha: 1)
        case "warm":
            view.backgroundColor = UIColor(red: 0.937, green: 0.925, blue: 0.906, alpha: 1)
        case "seaglass":
            view.backgroundColor = UIColor(red: 0.902, green: 0.937, blue: 0.937, alpha: 1)
        default:
            view.backgroundColor = UIColor(red: 0.902, green: 0.925, blue: 0.949, alpha: 1)
        }
        setNeedsStatusBarAppearanceUpdate()
    }

    private func loadRecord() {
        guard !loading else { return }
        loading = true
        ready = false
        web?.removeFromSuperview()
        web = nil
        LocalStore.shared.read { [weak self] saved in
            guard let self else { return }
            self.loading = false
            guard let page = self.page else { self.showError(); return }
            self.lastLoadedMod = saved.modifiedAt
            self.style(saved.skin)
            if saved.seed != "!" { self.reminders.load(saved.alerts) }

            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            let scripts = WKUserContentController()
            let seed = WKUserScript(
                source: "window.XBPhoneSeed='\(saved.seed)';",
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
            scripts.addUserScript(seed)
            scripts.add(PhoneBridge(self), name: "xiaobu")
            config.userContentController = scripts
            let panel = WKWebView(frame: self.view.bounds, configuration: config)
            panel.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            panel.navigationDelegate = self
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.scrollView.contentInsetAdjustmentBehavior = .never
            panel.scrollView.bounces = false
            panel.allowsBackForwardNavigationGestures = false
            self.web = panel
            self.view.addSubview(panel)
            panel.loadFileURL(page, allowingReadAccessTo: page)
        }
    }

    private func local(_ url: URL?) -> Bool {
        guard let url, let page, url.isFileURL else { return false }
        return url.standardizedFileURL.path == page.standardizedFileURL.path
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        let permitted = navigationAction.targetFrame?.isMainFrame == true && local(navigationAction.request.url)
        decisionHandler(permitted ? .allow : .cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === web { loadRecord() }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView === web { showError() }
    }

    private func showError() {
        guard presentedViewController == nil else { return }
        let problem = UIAlertController(title: "小步未能启动", message: "本机记录会保留，请重新加载。", preferredStyle: .alert)
        problem.addAction(UIAlertAction(title: "再试一次", style: .default) { [weak self] _ in self?.loadRecord() })
        present(problem, animated: true)
    }

    func emit(_ event: [String: Any]) {
        guard ready, let web else { return }
        web.callAsyncJavaScript(
            "window.XBReceive(message)",
            arguments: ["message": event],
            in: nil,
            in: .page,
            completionHandler: nil
        )
    }

    func syncFromDisk(alerts: [StepAlert]? = nil) {
        LocalStore.shared.read { [weak self] snap in
            guard let self else { return }
            self.lastLoadedMod = snap.modifiedAt
            self.style(snap.skin)
            if let alerts {
                self.reminders.load(alerts)
            } else if snap.seed != "!" {
                self.reminders.load(snap.alerts)
            }
            if self.ready, !snap.seed.isEmpty, snap.seed != "!" {
                self.emit(["kind": "sync", "seed": snap.seed])
            }
        }
    }

    func resume() {
        guard ready else { return }
        LocalStore.shared.read { [weak self] snap in
            guard let self else { return }
            var msg: [String: Any] = ["kind": "resume"]
            if snap.modifiedAt != self.lastLoadedMod, !snap.seed.isEmpty, snap.seed != "!" {
                self.lastLoadedMod = snap.modifiedAt
                self.style(snap.skin)
                msg["seed"] = snap.seed
                self.reminders.load(snap.alerts)
            }
            self.emit(msg)
            self.reminders.refresh()
            AppDelegate.current.sendIfReady()
        }
    }

    private func triggerHaptic(_ styleName: String) {
        if styleName == "success" {
            let gen = UINotificationFeedbackGenerator()
            gen.notificationOccurred(.success)
        } else {
            let gen = UIImpactFeedbackGenerator(style: .light)
            gen.impactOccurred()
        }
    }

    fileprivate func receive(_ input: WKScriptMessage) {
        guard input.webView === web, input.name == "xiaobu", input.frameInfo.isMainFrame,
              local(input.frameInfo.request.url ?? web?.url),
              let raw = input.body as? String, let data = raw.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let kind = message["kind"] as? String else { return }
        switch kind {
        case "ready":
            ready = true
            reminders.report()
            reminders.refresh()
            AppDelegate.current.sendIfReady()
        case "save":
            let seq = message["seq"] as? Int ?? 0
            if let prefs = (message["state"] as? [String: Any])?["prefs"] as? [String: Any] {
                style(LocalStore.resolveSkin(prefs))
            }
            let ticket = UIApplication.shared.beginBackgroundTask(withName: "Write daybook", expirationHandler: nil)
            LocalStore.shared.write(data) { [weak self, weak panel = web] result in
                defer { if ticket != .invalid { UIApplication.shared.endBackgroundTask(ticket) } }
                guard let self, let panel, panel === self.web else { return }
                if let (_, alerts) = result {
                    self.lastLoadedMod = Date()
                    self.emit(["kind": "saved", "seq": seq])
                    self.reminders.load(alerts)
                } else {
                    self.emit(["kind": "saveError"])
                }
            }
        case "permissions": reminders.refresh()
        case "enable": reminders.enable()
        case "disable": reminders.disable()
        case "test": reminders.test()
        case "haptic": triggerHaptic(message["style"] as? String ?? "light")
        case "settings":
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case "export":
            if let raw = message["raw"] as? String { exportBackup(raw) }
        default: break
        }
    }

    private func exportBackup(_ raw: String) {
        guard presentedViewController == nil else { return }
        do {
            cleanExport()
            let path = FileManager.default.temporaryDirectory.appendingPathComponent("小步备份-\(LocalStore.todayString()).json")
            try Data(raw.utf8).write(to: path, options: [.atomic, .completeFileProtection])
            exportURL = path
            let picker = UIDocumentPickerViewController(forExporting: [path], asCopy: true)
            picker.delegate = self
            present(picker, animated: true)
        } catch {
            emit(["kind": "message", "text": "未能导出备份，请检查剩余空间。"])
        }
    }

    private func cleanExport() {
        if let exportURL { try? FileManager.default.removeItem(at: exportURL) }
        exportURL = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { cleanExport() }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        cleanExport()
        if !urls.isEmpty { emit(["kind": "message", "text": "备份已导出"]) }
    }
}
