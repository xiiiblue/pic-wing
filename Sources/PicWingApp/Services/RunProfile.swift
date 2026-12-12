import AppKit
import PicWingCore

enum RunProfile {
    case production, development, demo

    static func resolve(arguments: [String], isReleaseApp: Bool) -> Self {
        if arguments.contains("--demo") { return .demo }
        return isReleaseApp ? .production : .development
    }

    static var current: Self {
        #if DEBUG
        let packaged = false
        #else
        let packaged = Bundle.main.bundleURL.pathExtension == "app"
            && Bundle.main.bundleIdentifier == "com.picwing.app"
        #endif
        return resolve(arguments: ProcessInfo.processInfo.arguments, isReleaseApp: packaged)
    }

    @MainActor
    func makeState(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppState {
        if self == .production { return AppState() }
        let root: URL
        if self == .demo {
            root = FileManager.default.temporaryDirectory.appendingPathComponent("PicWing-demo-" + UUID().uuidString)
        } else {
            root = URL.applicationSupportDirectory.appendingPathComponent("PicWing-Development")
        }
        let state = AppState(
            profile: self,
            configurationStore: ConfigurationStore(fileURL: root.appendingPathComponent("configuration.json")),
            historyStore: HistoryStore(fileURL: root.appendingPathComponent("history.json")),
            keychain: KeychainStore(service: "com.picwing.credentials.development"),
            pasteboard: self == .development && arguments.contains("--system-clipboard") ? .general : .withUniqueName()
        )
        if self == .demo {
            state.demoDirectory = root
            var sample = ProviderConfiguration.githubTemplate()
            sample.name = "PicWing Demo"
            sample.github?.repo = "example/demo"
            state.configuration = AppConfiguration(providers: [sample], activeProviderID: sample.id,
                                                   globalHotKeyEnabled: false)
            if let data = try? AppState.testImage {
                state.pasteboard.setData(data, forType: .png)
            }
        }
        return state
    }
}

/// 演示模式不访问云端。不保存图片，也不验证网络地址。
struct DemoStorage: StorageProvider {
    let id: String
    let name: String

    func upload(data: Data, objectKey: String, contentType: String) async throws -> URL {
        try await Task.sleep(for: .milliseconds(150))
        return URL(string: "https://demo.invalid/")!.appendingPathComponent(objectKey)
    }

    func testConnection() async throws -> Bool { true }
    func validatePublicURL(_ url: URL) async throws {}
}
