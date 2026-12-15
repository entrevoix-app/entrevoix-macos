import EntrevoixCore

@MainActor
final class CloudSyncLifecycleStore {
    enum Origin { case local, remote }
    private let preferencesModel: PreferencesStore
    private let cleanupLibraryCloudSync: CleanupLibraryCloudSync
    private let dictationDictionaryCloudSync: DictationDictionaryCloudSync

    init(preferencesModel: PreferencesStore, cleanupLibraryCloudSync: CleanupLibraryCloudSync, dictationDictionaryCloudSync: DictationDictionaryCloudSync) {
        self.preferencesModel = preferencesModel
        self.cleanupLibraryCloudSync = cleanupLibraryCloudSync
        self.dictationDictionaryCloudSync = dictationDictionaryCloudSync
        cleanupLibraryCloudSync.onRemoteLibrary = { [weak self] library in
            guard let self else { return }
            var preferences = self.preferencesModel.preferences
            preferences.cleanupPrompts = library.prompts
            preferences.cleanupWorkflows = library.workflows
            if case .workflow(let id) = preferences.activeCleanupSelection,
               let workflow = library.workflows.first(where: { $0.id == id }),
               !workflow.promptIDs.allSatisfy({ id in library.prompts.contains { $0.id == id } }) {
                preferences.activeCleanupSelection = preferences.cleanupFallbackSelection()
                if preferences.activeCleanupSelection == nil { preferences.cleanupEnabled = false }
            }
            preferences.normalizeCleanupSelection()
            if case .prompt(let id) = preferences.activeCleanupSelection,
               let prompt = preferences.cleanupPrompts.first(where: { $0.id == id }) {
                preferences.cleanupPrompt = prompt.instructions
                preferences.cleanupPromptMode = .custom
            }
            self.commitCleanupLibrary(preferences, origin: .remote)
        }
        dictationDictionaryCloudSync.onRemoteTerms = { [weak self] terms in
            guard let self else { return }
            var preferences = self.preferencesModel.preferences
            preferences.dictationDictionary = AppPreferences.normalizedDictationDictionary(terms)
            self.commitDictationDictionary(preferences, origin: .remote)
        }
    }

    func commitCleanupLibrary(_ preferences: AppPreferences, origin: Origin = .local) {
        let journal = cleanupLibraryCloudSync.journal
        switch origin {
        case .local:
            let previous = preferencesModel.preferences
            journal.recordCleanup(
                previous: CleanupLibrary(prompts: previous.cleanupPrompts, workflows: previous.cleanupWorkflows),
                desired: CleanupLibrary(prompts: preferences.cleanupPrompts, workflows: preferences.cleanupWorkflows))
        case .remote:
            guard journal.isAvailable else { return }
        }
        preferencesModel.update(preferences, to: .immediate)
        if case .local = origin { cleanupLibraryCloudSync.refresh() }
    }

    func commitDictationDictionary(_ preferences: AppPreferences, origin: Origin = .local) {
        let journal = dictationDictionaryCloudSync.journal
        switch origin {
        case .local:
            journal.recordDictionary(previous: preferencesModel.preferences.dictationDictionary, desired: preferences.dictationDictionary)
        case .remote:
            guard journal.isAvailable else { return }
        }
        preferencesModel.update(preferences, to: .immediate)
        if case .local = origin { dictationDictionaryCloudSync.refresh() }
    }

    func start(with preferences: AppPreferences, seedLocalLibrary: Bool) {
        cleanupLibraryCloudSync.start(with: CleanupLibrary(prompts: preferences.cleanupPrompts, workflows: preferences.cleanupWorkflows), seedLocalLibrary: seedLocalLibrary)
        dictationDictionaryCloudSync.start(with: preferences.dictationDictionary, seedLocalTerms: !preferences.dictationDictionary.isEmpty)
    }

    func publishCleanupLibrary() { cleanupLibraryCloudSync.publish(preferencesModel.preferences) }
    func publishDictationDictionary() { dictationDictionaryCloudSync.publish(preferencesModel.preferences.dictationDictionary) }
    func refreshCleanupLibrary() { cleanupLibraryCloudSync.refresh() }
    func refreshDictationDictionary() { dictationDictionaryCloudSync.refresh() }
}
