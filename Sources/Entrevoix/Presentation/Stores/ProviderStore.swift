import Foundation
import protocol EntrevoixFFI.CodexAccountProtocol
import enum EntrevoixFFI.EntrevoixError
import EntrevoixKit
import Observation

@MainActor
@Observable
final class ProviderStore {
    let preferencesStore: PreferencesStore

    private let modelCatalog: any RemoteModelDiscovering
    private let codexAccount: any CodexAccountProtocol
    private let audioCaptureTrimmingResources: any AudioCaptureTrimmingResourceManaging
    private let logStore: AppLogStore
    private let initialPreferencesAreFresh: Bool

    private(set) var discoveredModels: [UUID: [String]] = [:]
    private(set) var modelDiscoveryErrors: [UUID: String] = [:]
    private(set) var codexConnectionState: CodexConnectionState = .disconnected
    private(set) var audioCaptureTrimmingResourceState: AudioCaptureTrimmingResourceState = .checking

    @ObservationIgnored private var credentialStateTask: Task<Void, Never>?
    @ObservationIgnored private var authenticationTask: Task<Void, Never>?
    @ObservationIgnored private var authenticationGeneration = UUID()
    @ObservationIgnored private var modelDiscoveryTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var modelDiscoveryGenerations: [UUID: UUID] = [:]
    @ObservationIgnored private var audioCaptureTrimmingResourceTask: Task<Void, Never>?
    @ObservationIgnored private var audioCaptureTrimmingResourceGeneration = UUID()

    init(
        preferencesStore: PreferencesStore,
        modelCatalog: any RemoteModelDiscovering,
        codexAccount: any CodexAccountProtocol,
        audioCaptureTrimmingResources: any AudioCaptureTrimmingResourceManaging,
        logStore: AppLogStore,
        initialPreferencesAreFresh: Bool
    ) {
        self.preferencesStore = preferencesStore
        self.modelCatalog = modelCatalog
        self.codexAccount = codexAccount
        self.audioCaptureTrimmingResources = audioCaptureTrimmingResources
        self.logStore = logStore
        self.initialPreferencesAreFresh = initialPreferencesAreFresh
        refreshCodexConnectionState()
        refreshAudioCaptureTrimmingResourceState()
        if initialPreferencesAreFresh && preferences.trimLeadingAndTrailingSilence && preferences.reduceLongInternalPauses {
            downloadAudioCaptureTrimmingResource()
        }
    }

    var preferences: AppPreferences {
        get { preferencesStore.preferences }
        set { preferencesStore.update(newValue) }
    }

    var interfaceLocale: Locale {
        EntrevoixLocalization.locale(for: preferences.interfaceLanguage)
    }

    var providersSortedForDisplay: [ProviderCatalogEntry] {
        preferences.providerCatalog.sorted {
            providerName($0).localizedCaseInsensitiveCompare(providerName($1)) == .orderedAscending
        }
    }

    func providerName(_ entry: ProviderCatalogEntry) -> String {
        switch entry {
        case .apple:
            EntrevoixLocalization.text("provider.apple_local", defaultValue: "Apple (local)", locale: interfaceLocale)
        case .codex:
            EntrevoixLocalization.text("provider.openai_codex", defaultValue: "OpenAI (Codex)", locale: interfaceLocale)
        case .remote(let profile):
            profile.name
        }
    }

    func apiKey(for provider: ProviderIdentifier?) -> String {
        preferencesStore.apiKey(for: provider)
    }

    func setAPIKey(_ value: String, for provider: ProviderIdentifier?) {
        preferencesStore.setAPIKey(value, for: provider)
    }

    func setSTTProvider(_ id: ProviderIdentifier?) {
        guard id == nil || preferences.provider(for: id)?.supportsSTT == true else { return }
        preferences.selectedSTTProviderID = id
        if id == .apple, preferences.sttLanguage == .automatic {
            preferences.sttLanguage = .english
        }
        preferencesStore.savePreferencesImmediately()
        refreshAudioCaptureTrimmingResourceState()
    }

    func setTTTProvider(_ id: ProviderIdentifier?) {
        guard id == nil || preferences.provider(for: id)?.supportsTTT == true else { return }
        preferences.selectedTTTProviderID = id
        if id == nil { preferences.cleanupEnabled = false }
        preferencesStore.savePreferencesImmediately()
    }

    func addAppleProvider() {
        guard preferences.provider(for: .apple) == nil else { return }
        preferences.providerCatalog.append(.apple)
        if initialPreferencesAreFresh && preferences.selectedSTTProviderID == nil {
            preferences.selectedSTTProviderID = .apple
        }
        preferencesStore.savePreferencesImmediately()
    }

    func addCodexProvider() {
        guard preferences.provider(for: .codex) == nil else { return }
        preferences.providerCatalog.append(.codex(CodexProviderProfile()))
        if initialPreferencesAreFresh && preferences.selectedTTTProviderID == nil {
            preferences.selectedTTTProviderID = .codex
        }
        preferencesStore.savePreferencesImmediately()
    }

    func setCodexModel(_ model: CodexModel) {
        guard let index = preferences.providerCatalog.firstIndex(where: { $0.id == .codex }),
              case .codex(var profile) = preferences.providerCatalog[index] else { return }
        profile.model = model
        preferences.providerCatalog[index] = .codex(profile)
        preferencesStore.savePreferencesImmediately()
    }

    func connectCodex() {
        startCodexOperation(state: .connecting) { [codexAccount] in
            try await withTaskCancellationHandler {
                // `onCancel` runs first when already cancelled; do not start a login then.
                try Task.checkCancellation()
                try await codexAccount.connect()
            } onCancel: {
                codexAccount.cancelConnect()
            }
            return .connected
        }
    }

    /// Abandons a pending login, then shows what the Keychain actually holds.
    func cancelCodexConnection() {
        guard codexConnectionState == .connecting else { return }
        authenticationTask?.cancel()
        authenticationTask = nil
        refreshCodexConnectionState()
    }

    func disconnectCodex() {
        startCodexOperation(state: .disconnecting) { [codexAccount] in
            try await codexAccount.disconnect()
            return .disconnected
        }
    }

    func removeCodexProvider() {
        guard preferences.provider(for: .codex) != nil else { return }
        startCodexOperation(state: .disconnecting) { [codexAccount] in
            try await codexAccount.disconnect()
            return .disconnected
        } onSuccess: { [weak self] in
            self?.removeProviderEntry(.codex)
        }
    }

    func newRemoteProvider(kind: RemoteProviderKind) -> RemoteProviderProfile {
        switch kind {
        case .openAI: RemoteProviderProfile.openAI()
        case .openAICompatible: RemoteProviderProfile.compatible()
        case .anthropic: RemoteProviderProfile.anthropic()
        }
    }

    @discardableResult
    func addOpenAIProviderForOnboarding() -> ProviderIdentifier {
        if let existing = preferences.providerCatalog.first(where: {
            $0.remoteProfile?.kind == .openAI && $0.supportsSTT
        }) {
            setSTTProvider(existing.id)
            return existing.id
        }

        let profile = RemoteProviderProfile.openAI()
        let identifier = ProviderIdentifier.remote(profile.id)
        preferences.providerCatalog.append(.remote(profile))
        preferences.selectedSTTProviderID = identifier
        preferencesStore.savePreferencesImmediately()
        return identifier
    }

    func commitConfiguration() {
        preferencesStore.flushPendingWrites()
    }

    @discardableResult
    func saveRemoteProvider(_ draft: RemoteProviderProfile, apiKey: String) -> [ProviderValidationIssue] {
        var draft = draft
        draft.normalizeFixedProviderFields()
        let names = preferences.providerCatalog.compactMap { entry -> String? in
            guard case .remote(let profile) = entry, profile.id != draft.id else { return nil }
            return profile.name
        }
        let issues = draft.validationIssues(apiKey: apiKey, existingNames: names)
        guard issues.isEmpty else { return issues }
        if let index = preferences.providerCatalog.firstIndex(where: { $0.id == .remote(draft.id) }) {
            preferences.providerCatalog[index] = .remote(draft)
        } else {
            preferences.providerCatalog.append(.remote(draft))
            selectFirstProviderCapabilities()
        }
        preferencesStore.setAPIKey(apiKey, for: .remote(draft.id), to: .immediate)
        preferencesStore.savePreferencesImmediately()
        return []
    }

    private func selectFirstProviderCapabilities() {
        guard initialPreferencesAreFresh else { return }
        if preferences.selectedSTTProviderID == nil {
            preferences.selectedSTTProviderID = preferences.providerCatalog.first(where: {
                $0.remoteProfile?.stt != nil
            })?.id
        }
        if preferences.selectedTTTProviderID == nil {
            preferences.selectedTTTProviderID = preferences.providerCatalog.first(where: {
                $0.remoteProfile?.ttt != nil
            })?.id
        }
    }

    @discardableResult
    func removeProvider(_ id: ProviderIdentifier) -> Bool {
        guard id != .codex else { return false }
        if let remoteID = id.remoteID, !preferencesStore.removeProviderSecret(remoteID) { return false }
        removeProviderEntry(id)
        return true
    }

    func loadModels(for profile: RemoteProviderProfile) {
        let key = preferencesStore.apiKey(for: .remote(profile.id))
        guard var configuration = profile.configuration(for: profile.stt == nil ? .ttt : .stt) else { return }
        configuration.path = profile.modelsPath

        let generation = UUID()
        modelDiscoveryTasks[profile.id]?.cancel()
        modelDiscoveryGenerations[profile.id] = generation
        modelDiscoveryErrors[profile.id] = nil
        modelDiscoveryTasks[profile.id] = Task { [weak self, modelCatalog] in
            do {
                let models = try await modelCatalog.discoverModels(configuration: configuration, apiKey: key)
                try Task.checkCancellation()
                guard let self, self.modelDiscoveryGenerations[profile.id] == generation else { return }
                self.discoveredModels[profile.id] = models
                self.modelDiscoveryTasks[profile.id] = nil
            } catch is CancellationError {
                return
            } catch {
                guard let self, self.modelDiscoveryGenerations[profile.id] == generation else { return }
                self.modelDiscoveryErrors[profile.id] = EntrevoixLocalization.text(
                    "provider.models_load_failed",
                    defaultValue: "Could not load models. You can still enter one manually.",
                    locale: self.interfaceLocale
                )
                self.modelDiscoveryTasks[profile.id] = nil
            }
        }
    }

    func modelDiscoveryError(for providerID: UUID) -> String? {
        modelDiscoveryErrors[providerID]
    }

    func refreshAudioCaptureTrimmingResourceState() {
        let locale = trimmingResourceLocale
        let generation = UUID()
        audioCaptureTrimmingResourceGeneration = generation
        audioCaptureTrimmingResourceTask?.cancel()
        audioCaptureTrimmingResourceState = .checking
        audioCaptureTrimmingResourceTask = Task { [weak self, audioCaptureTrimmingResources] in
            let state = await audioCaptureTrimmingResources.preparationState(for: locale)
            guard !Task.isCancelled,
                  let self,
                  self.audioCaptureTrimmingResourceGeneration == generation else { return }
            self.audioCaptureTrimmingResourceState = state
            self.audioCaptureTrimmingResourceTask = nil
        }
    }

    func downloadAudioCaptureTrimmingResource() {
        let locale = trimmingResourceLocale
        let generation = UUID()
        audioCaptureTrimmingResourceGeneration = generation
        audioCaptureTrimmingResourceTask?.cancel()
        audioCaptureTrimmingResourceState = .downloading
        audioCaptureTrimmingResourceTask = Task { [weak self, audioCaptureTrimmingResources] in
            do {
                try await audioCaptureTrimmingResources.download(for: locale)
                try Task.checkCancellation()
                let state = await audioCaptureTrimmingResources.preparationState(for: locale)
                guard let self,
                      self.audioCaptureTrimmingResourceGeneration == generation else { return }
                self.audioCaptureTrimmingResourceState = state
                self.audioCaptureTrimmingResourceTask = nil
            } catch is CancellationError {
                return
            } catch {
                guard let self,
                      self.audioCaptureTrimmingResourceGeneration == generation else { return }
                self.audioCaptureTrimmingResourceState = .failed
                self.logStore.log("Audio trimming resource download failed: \(safeLogMessage(for: error))")
                self.audioCaptureTrimmingResourceTask = nil
            }
        }
    }

    func isValidSTTSelection(_ id: ProviderIdentifier?) -> Bool {
        guard let entry = preferences.provider(for: id), entry.supportsSTT else { return false }
        switch entry {
        case .apple:
            return preferences.sttLanguage != .automatic
        case .codex:
            return false
        case .remote(let profile):
            return profile.validationIssues(apiKey: apiKey(for: .remote(profile.id))).isEmpty
        }
    }

    private func refreshCodexConnectionState() {
        let generation = UUID()
        authenticationGeneration = generation
        credentialStateTask?.cancel()
        credentialStateTask = Task { [weak self, codexAccount] in
            do {
                let connected = try await codexAccount.isConnected()
                try Task.checkCancellation()
                guard let self, self.authenticationGeneration == generation else { return }
                self.codexConnectionState = connected ? .connected : .disconnected
                self.credentialStateTask = nil
            } catch where isCancellation(error) {
                return
            } catch {
                guard let self, self.authenticationGeneration == generation else { return }
                self.codexConnectionState = .failed
                self.logStore.log("Error: \(codexLogMessage(for: error))")
                self.credentialStateTask = nil
            }
        }
    }

    private var trimmingResourceLocale: Locale {
        Locale(identifier: preferences.sttLanguage.apiCode ?? Locale.current.identifier)
    }

    private func startCodexOperation(
        state: CodexConnectionState,
        operation: @escaping @MainActor () async throws -> CodexConnectionState,
        onSuccess: @escaping @MainActor () -> Void = {}
    ) {
        let generation = UUID()
        authenticationGeneration = generation
        credentialStateTask?.cancel()
        credentialStateTask = nil
        authenticationTask?.cancel()
        codexConnectionState = state
        authenticationTask = Task { [weak self] in
            do {
                let finalState = try await operation()
                try Task.checkCancellation()
                guard let self, self.authenticationGeneration == generation else { return }
                onSuccess()
                self.codexConnectionState = finalState
                self.authenticationTask = nil
            } catch where isCancellation(error) {
                return
            } catch {
                guard let self, self.authenticationGeneration == generation else { return }
                self.codexConnectionState = .failed
                self.logStore.log("Error: \(codexLogMessage(for: error))")
                self.authenticationTask = nil
            }
        }
    }

    private func removeProviderEntry(_ id: ProviderIdentifier) {
        preferences.providerCatalog.removeAll { $0.id == id }
        if preferences.selectedSTTProviderID == id { preferences.selectedSTTProviderID = nil }
        if preferences.selectedTTTProviderID == id {
            preferences.selectedTTTProviderID = nil
            preferences.cleanupEnabled = false
        }
        preferencesStore.savePreferencesImmediately()
    }
}

/// The core reports a cancelled login as `.Cancelled`, which means the same as `CancellationError`.
private func isCancellation(_ error: any Error) -> Bool {
    error is CancellationError || (error as? EntrevoixFFI.EntrevoixError) == .Cancelled
}

/// The core's log message is the only part of its errors that is safe to log.
private func codexLogMessage(for error: any Error) -> String {
    if case EntrevoixFFI.EntrevoixError.Failed(_, let logMessage?) = error { return logMessage }
    return safeLogMessage(for: error)
}
