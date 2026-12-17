import UIKit
import Capacitor
import WebKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }

        #if targetEnvironment(macCatalyst)
        windowScene.sizeRestrictions?.minimumSize = CGSize(width: 900, height: 640)
        #endif
        window = UIWindow(windowScene: windowScene)
        window?.rootViewController = NotujaViewController()
        window?.makeKeyAndVisible()

        SceneDelegateProxy.shared.scene(scene, willConnectTo: session, options: connectionOptions)
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        SceneDelegateProxy.shared.scene(scene, openURLContexts: URLContexts)
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        SceneDelegateProxy.shared.scene(scene, continue: userActivity)
    }
}

/// Most strona <-> aplikacja, ten sam kontrakt co na Androidzie (window.notujaNative):
/// platform() == "ios", version(), setRecording(active, title), isRecordingServiceActive(), reload().
/// Podczas nagrania ekran nie gaśnie, a po wyjściu do innej aplikacji nagranie trwa dalej
/// (UIBackgroundModes audio w Info.plist; mikrofon trzyma WebKit przez getUserMedia).
/// Na iPhonie dochodzi recorder(metoda, argumenty) -> Promise: natywne nagrywanie (NotujaRecorder),
/// które działa także przy zablokowanym ekranie. Wtedy ekran może gasnąć.
/// Ten sam projekt buduje się jako aplikacja na Maca (Mac Catalyst): wtedy platform() == "mac"
/// i dopisek NotujaMac zamiast NotujaIOS, żeby strona wiedziała, że to aplikacja z Mac App Store.
class NotujaViewController: CAPBridgeViewController {
    private static let handlerName = "notujaNative"
    private static let recorderHandlerName = "notujaRecorder"
    #if targetEnvironment(macCatalyst)
    private static let platform = "mac"
    private static let recorderScript = ""
    #else
    private static let platform = "ios"
    private static let recorderScript = """
    recorder: function (method, args) {
      return window.webkit.messageHandlers.\(recorderHandlerName).postMessage({ method: String(method), args: args || {} });
    },
    """
    #endif
    private var recording = false
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    override func webViewConfiguration(for instanceConfiguration: InstanceConfiguration) -> WKWebViewConfiguration {
        let config = super.webViewConfiguration(for: instanceConfiguration)
        #if targetEnvironment(macCatalyst)
        if let name = config.applicationNameForUserAgent {
            config.applicationNameForUserAgent = name.replacingOccurrences(of: "NotujaIOS/", with: "NotujaMac/")
        }
        #endif
        return config
    }

    override func capacitorDidLoad() {
        super.capacitorDidLoad()
        guard let webView = webView else { return }
        webView.allowsBackForwardNavigationGestures = true
        let controller = webView.configuration.userContentController
        controller.add(NotujaMessageProxy(owner: self), name: Self.handlerName)
        #if !targetEnvironment(macCatalyst)
        controller.addScriptMessageHandler(NotujaRecorderProxy(), contentWorld: .page, name: Self.recorderHandlerName)
        #endif
        controller.addUserScript(WKUserScript(source: Self.bridgeScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
        NotificationCenter.default.addObserver(self, selector: #selector(didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(willEnterForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    private static func bridgeScript() -> String {
        let raw = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let version = raw.filter { $0.isNumber || $0 == "." }
        return """
        (function () {
          var recording = false;
          function post(message) {
            try { window.webkit.messageHandlers.\(handlerName).postMessage(message); } catch (e) {}
          }
          post({ type: "page" });
          window.notujaNative = {
            platform: function () { return "\(platform)"; },
            version: function () { return "\(version)"; },
            setRecording: function (active, title) {
              recording = !!active;
              post({ type: "recording", active: !!active, title: String(title || "") });
            },
            isRecordingServiceActive: function () { return recording; },
            \(recorderScript)
            reload: function () { post({ type: "reload" }); }
          };
        })();
        """
    }

    fileprivate func handle(_ body: Any) {
        guard let message = body as? [String: Any], let type = message["type"] as? String else { return }
        switch type {
        case "recording":
            setRecording(message["active"] as? Bool ?? false)
        case "page":
            // Nowa strona to koniec nagrania w poprzedniej (tak samo jak onPageStarted na Androidzie).
            setRecording(false)
        case "reload":
            if let url = bridge?.config.serverURL {
                webView?.load(URLRequest(url: url))
            }
        default:
            break
        }
    }

    private func setRecording(_ active: Bool) {
        guard active != recording else { return }
        recording = active
        // Natywne nagrywanie działa przy zablokowanym ekranie, więc ekran może gasnąć (bateria, telefon w kieszeni).
        UIApplication.shared.isIdleTimerDisabled = active && !NotujaRecorder.shared.isActive
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if !active {
            endBackgroundTask()
        }
    }

    @objc private func didEnterBackground() {
        guard recording, backgroundTask == .invalid else { return }
        // Zapas czasu na wysłanie ostatniej części nagrania, gdyby system wstrzymał przechwytywanie.
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "NotujaNagranie") { [weak self] in
            self?.endBackgroundTask()
        }
    }

    @objc private func willEnterForeground() {
        endBackgroundTask()
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}

/// WKUserContentController trzyma obsługę wiadomości na stałe; pośrednik nie trzyma kontrolera.
@MainActor
private final class NotujaMessageProxy: NSObject, WKScriptMessageHandler {
    weak var owner: NotujaViewController?

    init(owner: NotujaViewController) {
        self.owner = owner
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        owner?.handle(message.body)
    }
}

#if !targetEnvironment(macCatalyst)
/// window.notujaNative.recorder(metoda, argumenty): odpowiedź wraca do strony jako wynik Promise.
@MainActor
private final class NotujaRecorderProxy: NSObject, WKScriptMessageHandlerWithReply {
    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void
    ) {
        guard let body = message.body as? [String: Any], let method = body["method"] as? String else {
            replyHandler(["ok": false, "error": "bad"], nil)
            return
        }
        NotujaRecorder.shared.call(method, body["args"] as? [String: Any] ?? [:]) { result in
            replyHandler(result, nil)
        }
    }
}
#endif
