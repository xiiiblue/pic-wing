import AppKit
import PicWingCore

// 延迟保存与图床事务共用一条写入队列，避免旧的快照覆盖刚保存的图床。
final class PreferenceWriter: Sendable {
    private let queue = DispatchQueue(label: "com.picwing.preferences", qos: .utility)

    func enqueue(_ value: AppConfiguration, to store: ConfigurationStore,
                 completion: @escaping @MainActor @Sendable (String?) -> Void) {
        queue.async {
            let message: String?
            do {
                try store.save(value)
                message = nil
            } catch {
                message = error.localizedDescription
            }
            Task { @MainActor in completion(message) }
        }
    }

    func saveNow(_ value: AppConfiguration, to store: ConfigurationStore) throws {
        try queue.sync { try store.save(value) }
    }
}

extension AppState {
    func setActiveProvider(id: String) {
        configuration.activeProviderID = id
    }

    func hasStoredSecret(for provider: ProviderConfiguration) -> Bool {
        storedSecretAccounts.contains(provider.secretAccount)
    }

    func refreshStoredSecrets() {
        guard !isDemo else { return }
        secretCheckTask?.cancel()
        let accounts = Set(configuration.providers.map(\.secretAccount))
        let store = keychain
        secretCheckTask = Task { [weak self] in
            let saved = await Task.detached(priority: .utility) {
                accounts.filter { (try? store.readSecret(account: $0))?.isEmpty == false }
            }.value
            guard !Task.isCancelled else { return }
            self?.storedSecretAccounts = saved
        }
    }

    func saveProvider(_ provider: ProviderConfiguration, secret: String) throws {
        guard configurationLoaded, !isDemo else { throw ConfigurationStoreError.unreadable }
        var provider = provider
        let existingSecret = try keychain.readSecret(account: provider.secretAccount)
        let oldAccount = provider.secretAccount
        if secret.isEmpty && (existingSecret ?? "").isEmpty {
            throw ProviderFactoryError.missingSecret(providerName: provider.name)
        }
        let hasNewSecret = !secret.isEmpty && secret != existingSecret
        if hasNewSecret {
            if existingSecret != nil { provider.secretAccount = "provider.\(provider.id).\(UUID().uuidString).secret" }
            try keychain.saveSecret(secret, account: provider.secretAccount)
        }

        var updated = configuration
        if let index = updated.providers.firstIndex(where: { $0.id == provider.id }) {
            updated.providers[index] = provider
        } else {
            updated.providers.append(provider)
        }
        if updated.activeProviderID == nil { updated.activeProviderID = provider.id }
        do {
            try saveConfiguration(updated)
        } catch {
            if hasNewSecret { try? keychain.deleteSecret(account: provider.secretAccount) }
            throw error
        }
        secretCheckTask?.cancel()
        storedSecretAccounts.remove(oldAccount)
        storedSecretAccounts.insert(provider.secretAccount)
        refreshStoredSecrets()
        if provider.secretAccount != oldAccount, !updated.providers.contains(where: { $0.secretAccount == oldAccount }) {
            do {
                try keychain.deleteSecret(account: oldAccount)
            } catch {
                showToast(.error, message: L("图床已保存，旧密钥未清理。") + error.localizedDescription)
            }
        }
    }

    func deleteProvider(_ provider: ProviderConfiguration) throws {
        var updated = configuration
        updated.providers.removeAll { $0.id == provider.id }
        if updated.activeProviderID == provider.id {
            updated.activeProviderID = updated.providers.first?.id
        }
        try saveConfiguration(updated)
        refreshStoredSecrets()
        if !updated.providers.contains(where: { $0.secretAccount == provider.secretAccount }) {
            try keychain.deleteSecret(account: provider.secretAccount)
        }
    }

    func testProvider(_ providerConfiguration: ProviderConfiguration, secret: String?) async throws -> Bool {
        guard !isDemo else { throw AppStateError.serverStopped }
        let provider = try RuntimeProviderFactory.makeProvider(
            from: providerConfiguration, keychain: keychain, secretOverride: secret
        )
        return try await provider.testConnection()
    }

    func uploadProviderTestImage(
        _ configuration: ProviderConfiguration, secret: String?, onStage: @escaping @Sendable (UploadStage) async -> Void
    ) async throws -> UploadOutcome {
        guard !isDemo else { throw AppStateError.serverStopped }
        let provider = try RuntimeProviderFactory.makeProvider(
            from: configuration, keychain: keychain, secretOverride: secret
        )
        return try await UploadService(provider: provider).upload(
            data: Self.testImage, originalFilename: Self.testImageFilename,
            options: UploadOptions(namingTemplate: "picwing-test/{filename}-{uuid}.{ext}",
                                   useFilenameAsAltText: self.configuration.useFilenameAsAltText),
            onStage: onStage
        )
    }

    func applyHotKeySettings() {
        hotKeyError = nil
        hotKeyManager.unregister()
        guard !isDemo, !usesPrivateClipboard, configuration.globalHotKeyEnabled else { return }
        do {
            try hotKeyManager.register { [weak self] in
                Task { @MainActor in
                    _ = self?.uploadClipboard()
                }
            }
        } catch {
            hotKeyError = error.localizedDescription
        }
    }

    func syncLoginItem() {
        guard !isDevelopment, configurationLoaded, Bundle.main.bundleURL.pathExtension == "app" else { return }
        let enabled = LaunchAtLoginService.isEnabled
        if configuration.launchAtLoginEnabled != enabled { configuration.launchAtLoginEnabled = enabled }
    }

    func setLaunchAtLoginEnabled(_ enabled: Bool) {
        guard !isDevelopment else { return }
        launchError = nil
        do {
            try LaunchAtLoginService.setEnabled(enabled)
            if enabled && !LaunchAtLoginService.isEnabled {
                launchError = L("请在系统设置的登录项中允许PicWing启动。")
            }
        } catch {
            launchError = error.localizedDescription
        }
        syncLoginItem()
    }

    func openDataDirectoryInFinder() {
        try? FileManager.default.createDirectory(at: dataDirectoryURL, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([dataDirectoryURL])
    }

    private func saveConfiguration(_ updated: AppConfiguration) throws {
        guard configurationLoaded, !isDemo else { throw ConfigurationStoreError.unreadable }
        try preferences.saveNow(updated, to: configurationStore)
        preferenceRevision += 1
        preferenceSaveTask?.cancel()
        preferenceSaveTask = nil
        updatingSavedConfiguration = true
        configuration = updated
        updatingSavedConfiguration = false
        configurationWarning = nil
    }

    func persistConfiguration() {
        guard configurationLoaded, !isDemo, !updatingSavedConfiguration else { return }
        preferenceRevision += 1
        let revision = preferenceRevision
        preferenceSaveTask?.cancel()
        preferenceSaveTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            guard let self, self.preferenceRevision == revision else { return }
            self.preferences.enqueue(self.configuration, to: self.configurationStore) { [weak self] message in
                guard let self, self.preferenceRevision == revision else { return }
                self.configurationWarning = message
                if message == nil { self.preferenceSaveTask = nil }
            }
        }
    }

    func flushPreferences() {
        guard preferenceSaveTask != nil else { return }
        do { try saveConfiguration(configuration) }
        catch { configurationWarning = error.localizedDescription }
    }
}
