import Foundation
import EntrevoixCore
import Observation

@MainActor
@Observable
final class PromptLibraryStore {
    private let preferencesModel: PreferencesStore
    private let exportReader: any CleanupPromptExportReading
    private let libraryDidChange: () -> Void
    private let commitLibrary: ((AppPreferences) -> Void)?

    init(
        preferencesModel: PreferencesStore,
        exportReader: any CleanupPromptExportReading,
        libraryDidChange: @escaping () -> Void = {},
        commitLibrary: ((AppPreferences) -> Void)? = nil
    ) {
        self.preferencesModel = preferencesModel
        self.exportReader = exportReader
        self.libraryDidChange = libraryDidChange
        self.commitLibrary = commitLibrary
    }

    var activePrompt: CleanupPrompt? {
        guard case .prompt(let activeID) = preferences.activeCleanupSelection else { return nil }
        return preferences.cleanupPrompts.first { $0.id == activeID }
    }

    var activeWorkflow: CleanupWorkflow? {
        guard case .workflow(let activeID) = preferences.activeCleanupSelection else { return nil }
        return preferences.cleanupWorkflows.first {
            $0.id == activeID && $0.isValid
                && $0.promptIDs.allSatisfy { id in preferences.cleanupPrompts.contains { $0.id == id } }
        }
    }

    var activeSelection: CleanupTransformationSelection? { preferences.activeCleanupSelection }
    var prompts: [CleanupPrompt] { preferences.cleanupPrompts }
    var workflows: [CleanupWorkflow] { preferences.cleanupWorkflows }

    func makeExport() -> CleanupPromptExport {
        CleanupPromptExport(prompts: preferences.cleanupPrompts)
    }

    func importPrompts(from url: URL) -> Result<CleanupPromptImportResult, CleanupPromptImportError> {
        do {
            let export = try exportReader.readExport(at: url)
            let result = CleanupPromptLibrary.importing(export.prompts, into: preferences.cleanupPrompts)
            guard !result.importedPrompts.isEmpty else { return .success(result) }

            var next = preferences
            next.cleanupPrompts.append(contentsOf: result.importedPrompts)
            if next.activeCleanupSelection == nil, let first = result.importedPrompts.first {
                next.activeCleanupSelection = .prompt(first.id)
                next.cleanupPrompt = first.instructions
                next.cleanupPromptMode = .custom
            }
            commit(next)
            return .success(result)
        } catch let error {
            return .failure(error)
        }
    }

    var differsFromDefault: Bool {
        guard preferences.cleanupWorkflows.isEmpty,
              preferences.cleanupPrompts.count == 1,
              let prompt = preferences.cleanupPrompts.first else { return true }
        return prompt.name != "Standard"
            || prompt.systemImageName != "wand.and.stars"
            || prompt.instructions != EntrevoixLocalization.defaultCleanupPrompt(locale: interfaceLocale)
    }

    func setActive(_ id: UUID?) {
        let selection = id.map(CleanupTransformationSelection.prompt)
        setActiveSelection(selection)
    }

    func setActiveWorkflow(_ id: UUID?) {
        let selection = id.map(CleanupTransformationSelection.workflow)
        setActiveSelection(selection)
    }

    func setActiveSelection(_ selection: CleanupTransformationSelection?) {
        guard selection == nil || preferences.isValidCleanupSelection(selection) else { return }
        if case .workflow(let id) = selection {
            guard let workflow = preferences.cleanupWorkflows.first(where: { $0.id == id }),
                  workflow.promptIDs.allSatisfy({ id in preferences.cleanupPrompts.contains { $0.id == id } }) else { return }
        }
        guard preferences.activeCleanupSelection != selection else { return }
        preferences.activeCleanupSelection = selection
        if let activePrompt {
            preferences.cleanupPrompt = activePrompt.instructions
            preferences.cleanupPromptMode = .custom
        }
        preferencesModel.savePreferencesImmediately()
    }

    @discardableResult
    func save(_ prompt: CleanupPrompt) -> CleanupPromptValidationError? {
        let value: CleanupPrompt
        switch CleanupPromptLibrary.validatedSaving(prompt, into: preferences.cleanupPrompts) {
        case .success(let prompt): value = prompt
        case .failure(let error): return error
        }
        var next = preferences
        if let index = next.cleanupPrompts.firstIndex(where: { $0.id == prompt.id }) {
            next.cleanupPrompts[index] = value
        } else {
            next.cleanupPrompts.append(value)
        }
        if next.activeCleanupSelection == nil {
            next.activeCleanupSelection = .prompt(value.id)
        }
        if next.activeCleanupPromptID == value.id {
            next.cleanupPrompt = value.instructions
            next.cleanupPromptMode = .custom
        }
        commit(next)
        return nil
    }

    func delete(id: UUID) {
        guard let index = preferences.cleanupPrompts.firstIndex(where: { $0.id == id }) else { return }
        var next = preferences
        next.cleanupPrompts.remove(at: index)
        next.cleanupWorkflows = next.cleanupWorkflows.map { workflow in
            var value = workflow
            value.promptIDs.removeAll { $0 == id }
            return value
        }
        next.normalizeCleanupSelection()
        synchronizeLegacyPrompt(in: &next)
        commit(next)
    }

    @discardableResult
    func saveWorkflow(_ workflow: CleanupWorkflow) -> CleanupWorkflowValidationError? {
        guard workflow.promptIDs.allSatisfy({ id in preferences.cleanupPrompts.contains(where: { $0.id == id }) }) else {
            return .missingPrompt
        }
        let value: CleanupWorkflow
        switch CleanupWorkflowLibrary.validatedSaving(workflow, into: preferences.cleanupWorkflows) {
        case .success(let workflow): value = workflow
        case .failure(let error): return error
        }
        var next = preferences
        if let index = next.cleanupWorkflows.firstIndex(where: { $0.id == value.id }) {
            next.cleanupWorkflows[index] = value
        } else {
            next.cleanupWorkflows.append(value)
        }
        if next.activeCleanupSelection == nil {
            next.activeCleanupSelection = .workflow(value.id)
        }
        commit(next)
        return nil
    }

    func deleteWorkflow(id: UUID) {
        guard let index = preferences.cleanupWorkflows.firstIndex(where: { $0.id == id }) else { return }
        var next = preferences
        next.cleanupWorkflows.remove(at: index)
        next.normalizeCleanupSelection()
        synchronizeLegacyPrompt(in: &next)
        commit(next)
    }

    func reset() {
        let prompt = CleanupPrompt(
            id: AppPreferences.defaultCleanupPromptID,
            name: "Standard",
            systemImageName: "wand.and.stars",
            instructions: EntrevoixLocalization.defaultCleanupPrompt(locale: interfaceLocale)
        )
        var next = preferences
        next.cleanupPrompts = [prompt]
        next.cleanupWorkflows = next.cleanupWorkflows.map { workflow in
            var value = workflow
            value.promptIDs = []
            return value
        }
        next.activeCleanupSelection = .prompt(prompt.id)
        next.cleanupPrompt = prompt.instructions
        next.cleanupPromptMode = .localizedDefault
        commit(next)
    }

    private var preferences: AppPreferences {
        get { preferencesModel.preferences }
        set { preferencesModel.update(newValue, to: .immediate) }
    }

    private var interfaceLocale: Locale {
        EntrevoixLocalization.locale(for: preferences.interfaceLanguage)
    }

    private func commit(_ next: AppPreferences) {
        if let commitLibrary {
            commitLibrary(next)
        } else {
            preferencesModel.update(next, to: .immediate)
        }
        libraryDidChange()
    }

    private func synchronizeLegacyPrompt(in preferences: inout AppPreferences) {
        guard case .prompt(let id) = preferences.activeCleanupSelection,
              let prompt = preferences.cleanupPrompts.first(where: { $0.id == id }) else { return }
        preferences.cleanupPrompt = prompt.instructions
        preferences.cleanupPromptMode = .custom
    }
}
