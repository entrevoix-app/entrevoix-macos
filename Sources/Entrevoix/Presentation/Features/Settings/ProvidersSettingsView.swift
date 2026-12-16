import AppKit
import EntrevoixKit
import SwiftUI

struct ProvidersSettingsView: View {
    @Environment(ProviderStore.self) private var model
    @State private var selection: ProviderIdentifier?
    @State private var isShowingCatalog = true
    @State private var draft: RemoteProviderProfile?
    @State private var draftKey = ""
    @State private var validation: [ProviderValidationIssue] = []
    @State private var showDeleteConfirmation = false

    var body: some View {
        Group {
            if isShowingCatalog {
                ProviderCatalogView(
                    onConfigure: configure,
                    onAddApple: addApple,
                    onAddCodex: addCodex,
                    onAddRemote: begin
                )
            } else {
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onChange(of: selection) { _, id in
            if id == .codex { draft = nil; return }
            guard let profile = model.preferences.remoteProfile(for: id) else {
                if id?.remoteID != draft?.id { draft = nil }
                return
            }
            begin(profile)
        }
        .alert(text("provider.remove_title", "Remove provider?"), isPresented: $showDeleteConfirmation) {
            Button(text("action.remove", "Remove"), role: .destructive) {
                if let selection {
                    if selection == .codex { model.removeCodexProvider() } else { _ = model.removeProvider(selection) }
                    self.selection = nil; draft = nil
                }
            }
            Button(text("action.cancel", "Cancel"), role: .cancel) {}
        } message: {
            Text(text("provider.remove_message", "Its API key is removed first. Selected STT and TTT capabilities will be deselected."))
        }
        .toolbar {
            if !isShowingCatalog {
                ToolbarItem(placement: .navigation) {
                    Button(action: showCatalog) {
                        Label(text("provider.back_to_catalog", "All providers"), systemImage: "chevron.left")
                    }
                }
            }
            if !isShowingCatalog, selection != nil {
                ToolbarItemGroup(placement: .primaryAction) {
                    if draft != nil {
                        Button(text("action.save", "Save"), action: save)
                    }
                    Menu {
                        Button(role: .destructive) {
                            showDeleteConfirmation = true
                        } label: {
                            Label(text("action.remove", "Remove"), systemImage: "trash")
                        }
                    } label: {
                        Label(text("provider.actions", "Provider actions"), systemImage: "ellipsis.circle")
                    }
                    .menuStyle(.button)
                }
            }
        }
    }

    @ViewBuilder private var detail: some View {
        if selection == .apple {
            Form {
                Section(model.providerName(.apple)) {
                    Label(text("provider.apple_privacy", "Speech transcription and text cleanup run on this Mac. No audio or text is sent to a network provider."), systemImage: "lock.fill")
                    Label(text("provider.apple_assets", "Speech availability is checked before recording. Download required speech assets from the STT settings."), systemImage: "waveform")
                    Label(text("provider.apple_intelligence", "Apple Intelligence availability is checked before cleanup."), systemImage: "apple.intelligence")
                }
            }
            .formStyle(.grouped)
            .settingsFormContentMargins()
        } else if selection == .codex, let profile = model.preferences.provider(for: .codex)?.codexProfile {
            CodexProviderEditor(model: model, profile: profile)
        } else if let draft {
            RemoteProviderEditor(model: model, draft: binding(for: draft), apiKey: $draftKey, validation: validation, onLoadModels: { model.loadModels(for: $0) }, onSave: save)
        } else {
            ContentUnavailableView(text("provider.none_selected", "No provider selected"), systemImage: "network", description: Text(text("provider.empty_description", "Add a local Apple or remote provider to begin.")))
        }
    }

    private func begin(_ profile: RemoteProviderProfile) {
        draft = profile
        draftKey = model.apiKey(for: .remote(profile.id))
        validation = []
        selection = .remote(profile.id)
        isShowingCatalog = false
    }

    private func configure(_ entry: ProviderCatalogEntry) {
        switch entry {
        case .remote(let profile):
            begin(profile)
        case .apple, .codex:
            selection = entry.id
            draft = nil
            validation = []
            isShowingCatalog = false
        }
    }

    private func addApple() {
        model.addAppleProvider()
        configure(.apple)
    }

    private func addCodex() {
        model.addCodexProvider()
        configure(.codex(CodexProviderProfile()))
    }

    private func showCatalog() {
        selection = nil
        draft = nil
        draftKey = ""
        validation = []
        isShowingCatalog = true
    }

    private func binding(for profile: RemoteProviderProfile) -> Binding<RemoteProviderProfile> {
        Binding(get: { draft ?? profile }, set: { draft = $0; validation = [] })
    }

    private func save() {
        guard let draft else { return }
        validation = model.saveRemoteProvider(draft, apiKey: draftKey)
        if validation.isEmpty { showCatalog() }
    }

    private func text(_ key: String, _ fallback: String) -> String {
        EntrevoixLocalization.text(key, defaultValue: fallback, locale: model.interfaceLocale)
    }
}

struct ProviderCatalogView: View {
    @Environment(ProviderStore.self) private var model
    let onConfigure: (ProviderCatalogEntry) -> Void
    let onAddApple: () -> Void
    let onAddCodex: () -> Void
    let onAddRemote: (RemoteProviderProfile) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !model.providersSortedForDisplay.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(text("provider.configured_title", "Configured providers"))
                            .font(.headline)

                        let providers = model.providersSortedForDisplay
                        VStack(spacing: 0) {
                            ForEach(providers.indices, id: \.self) { index in
                                let entry = providers[index]
                                ProviderSummaryCard(entry: entry, onConfigure: { onConfigure(entry) })
                                if index < providers.index(before: providers.endIndex) {
                                    Divider()
                                        .padding(.leading, ProviderSummaryCard.textLeadingInset)
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text(text("provider.add_another", "Add a provider"))
                        .font(.headline)

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 0)],
                        alignment: .leading,
                        spacing: 0
                    ) {
                        if !model.preferences.providerCatalog.contains(where: { $0.id == .apple }) {
                            ProviderAddCard(
                                title: model.providerName(.apple),
                                icon: .system("apple.logo"),
                                action: onAddApple
                            )
                        }
                        if !model.preferences.providerCatalog.contains(where: { $0.id == .codex }) {
                            ProviderAddCard(
                                title: model.providerName(.codex(CodexProviderProfile())),
                                icon: .openAI,
                                action: onAddCodex
                            )
                        }
                        ProviderAddCard(
                            title: text("provider.openai", "OpenAI"),
                            icon: .openAI,
                            action: { onAddRemote(model.newRemoteProvider(kind: .openAI)) }
                        )
                        ProviderAddCard(
                            title: text("provider.anthropic", "Anthropic"),
                            icon: .anthropic,
                            action: { onAddRemote(model.newRemoteProvider(kind: .anthropic)) }
                        )
                        ProviderAddCard(
                            title: text("provider.openai_compatible", "OpenAI-compatible"),
                            icon: .system("network"),
                            action: { onAddRemote(model.newRemoteProvider(kind: .openAICompatible)) }
                        )
                    }
                }
            }
        }
        .settingsPageContentMargins()
        .contentMargins(.bottom, SettingsLayout.contentBottomInset, for: .scrollContent)
    }

    private func text(_ key: String, _ fallback: String) -> String {
        EntrevoixLocalization.text(key, defaultValue: fallback, locale: model.interfaceLocale)
    }
}

private struct ProviderSummaryCard: View {
    static let contentInset: CGFloat = 12
    static let iconSpacing: CGFloat = 12
    static let textLeadingInset = contentInset + ProviderIcon.size + iconSpacing

    @Environment(ProviderStore.self) private var model
    let entry: ProviderCatalogEntry
    let onConfigure: () -> Void

    var body: some View {
        HStack(spacing: Self.iconSpacing) {
            ProviderIcon(icon: icon(for: entry))

            VStack(alignment: .leading, spacing: 2) {
                Text(model.providerName(entry))
                    .fontWeight(.semibold)
                Text(capabilities(for: entry))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 12)

            Button(text("action.configure", "Configure"), action: onConfigure)
                .buttonStyle(.borderedProminent)
        }
        .padding(Self.contentInset)
    }

    private func capabilities(for entry: ProviderCatalogEntry) -> String {
        var values: [String] = []
        if entry.supportsSTT { values.append(text("provider.speech_to_text", "Speech to text")) }
        if entry.supportsTTT { values.append(text("provider.text_cleanup", "Text cleanup")) }
        return values.joined(separator: " · ")
    }

    private func icon(for entry: ProviderCatalogEntry) -> ProviderIcon.Kind {
        switch entry {
        case .apple: .system("apple.logo")
        case .codex: .openAI
        case .remote(let profile):
            switch profile.kind {
            case .openAI: .openAI
            case .anthropic: .anthropic
            case .openAICompatible: .system("network")
            }
        }
    }

    private func text(_ key: String, _ fallback: String) -> String {
        EntrevoixLocalization.text(key, defaultValue: fallback, locale: model.interfaceLocale)
    }
}

private struct ProviderAddCard: View {
    let title: String
    let icon: ProviderIcon.Kind
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ProviderIcon(icon: icon)
                Text(title)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "plus")
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                isHovering ? Color.accentColor.opacity(0.05) : .clear,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(Text(title))
    }
}

private struct ProviderIcon: View {
    static let size: CGFloat = 28

    enum Kind {
        case openAI
        case anthropic
        case system(String)
    }

    let icon: Kind

    var body: some View {
        Group {
            switch icon {
            case .openAI:
                if let image = openAIImage {
                    Image(nsImage: image)
                        .resizable()
                        .renderingMode(.template)
                        .foregroundStyle(.primary)
                        .scaledToFit()
                        .frame(width: Self.size, height: Self.size)
                } else {
                    Image(systemName: "circle.grid.2x2")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Color.accentColor)
                }
            case .anthropic:
                if let image = anthropicImage {
                    Image(nsImage: image)
                        .resizable()
                        .renderingMode(.template)
                        .foregroundStyle(.primary)
                        .scaledToFit()
                        .frame(width: 20, height: 20)
                } else {
                    Image(systemName: "sparkles")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Color.accentColor)
                }
            case .system(let systemImage):
                Image(systemName: systemImage)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)
            }
        }
            .frame(width: Self.size, height: Self.size)
            .background(backgroundColor, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                if case .openAI = icon {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                } else if case .anthropic = icon {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private var openAIImage: NSImage? {
        guard let url = EntrevoixLocalization.resourceURL(forResource: "openai-blossom", withExtension: "svg"),
              let image = NSImage(contentsOf: url) else {
            return nil
        }
        image.isTemplate = true
        return image
    }

    private var anthropicImage: NSImage? {
        guard let url = EntrevoixLocalization.resourceURL(forResource: "anthropic-ai", withExtension: "svg"),
              let image = NSImage(contentsOf: url) else {
            return nil
        }
        image.isTemplate = true
        return image
    }

    private var backgroundColor: Color {
        switch icon {
        case .openAI, .anthropic:
            return Color(nsColor: .controlBackgroundColor)
        case .system:
            return Color.accentColor.opacity(0.14)
        }
    }
}

private struct CodexProviderEditor: View {
    @Bindable var model: ProviderStore
    let profile: CodexProviderProfile

    var body: some View {
        Form {
            Section(model.providerName(.codex(CodexProviderProfile()))) {
                Label(text("codex.description", "Use your ChatGPT account to improve transcriptions."), systemImage: "person.crop.circle")
                connectionControls
            }
            Section(text("codex.cleanup", "Text cleanup")) {
                Picker(text("codex.model", "Model"), selection: Binding(
                    get: { model.preferences.provider(for: .codex)?.codexProfile?.model ?? profile.model },
                    set: { model.setCodexModel($0) }
                )) {
                    ForEach(CodexModel.allCases) { Text($0.rawValue).tag($0) }
                }
                Text(text("codex.ttt_only", "OpenAI (Codex) is available for text cleanup only. Choose a separate speech-to-text provider."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .settingsFormContentMargins()
    }

    private func text(_ key: String, _ fallback: String) -> String {
        EntrevoixLocalization.text(key, defaultValue: fallback, locale: model.interfaceLocale)
    }

    @ViewBuilder private var connectionControls: some View {
        switch model.codexConnectionState {
        case .disconnected:
            Button(text("codex.connect", "Connect ChatGPT"), action: model.connectCodex).buttonStyle(.borderedProminent)
        case .connecting:
            HStack {
                ProgressView()
                Text(text("codex.connecting", "Connecting to ChatGPT…"))
                Spacer()
                Button(text("action.cancel", "Cancel"), action: model.cancelCodexConnection).buttonStyle(.bordered)
            }
        case .disconnecting:
            HStack {
                ProgressView()
                Text(text("codex.disconnecting", "Disconnecting from ChatGPT…"))
            }
        case .connected:
            HStack {
                Label(text("codex.connected", "Connected"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Spacer()
                Button(text("codex.disconnect", "Disconnect"), action: model.disconnectCodex).buttonStyle(.bordered)
            }
        case .failed:
            HStack {
                Label(text("error.codex_connection_failed", "Could not connect to ChatGPT."), systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                Spacer()
                Button(text("codex.connect", "Connect ChatGPT"), action: model.connectCodex).buttonStyle(.bordered)
            }
        }
    }
}

private struct RemoteProviderEditor: View {
    @Bindable var model: ProviderStore
    @Binding var draft: RemoteProviderProfile
    @Binding var apiKey: String
    let validation: [ProviderValidationIssue]
    let onLoadModels: (RemoteProviderProfile) -> Void
    let onSave: () -> Void

    var body: some View {
        Form {
            if draft.kind == .anthropic {
                Section(text("provider.anthropic", "Anthropic")) {
                    TextField(text("field.name", "Name"), text: $draft.name)
                    SecureField(text("field.api_key", "API key"), text: $apiKey)
                    TextField(text("field.ttt_model", "TTT model"), text: Binding(get: { draft.ttt?.model ?? "" }, set: { draft.ttt?.model = $0 }))
                    Label(text("provider.anthropic_ttt_only", "Anthropic is available for text cleanup only. Its endpoint and authentication are preconfigured."), systemImage: "text.badge.checkmark")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section(draft.kind == .openAI ? text("provider.openai", "OpenAI") : text("provider.openai_compatible", "OpenAI-compatible")) {
                TextField(text("field.name", "Name"), text: $draft.name)
                TextField(text("field.base_url", "Base URL"), text: $draft.baseURL).disabled(draft.kind == .openAI)
                Picker(text("field.authentication", "Authentication"), selection: $draft.authentication) {
                    ForEach(AuthenticationMode.allCases) { Text($0.title(locale: model.interfaceLocale)).tag($0) }
                }.disabled(draft.kind == .openAI)
                if draft.authentication != .none {
                    SecureField(text("field.api_key", "API key"), text: $apiKey)
                    if draft.authentication == .apiKey { TextField(text("field.header_name", "Header name"), text: $draft.customHeaderName) }
                }
                if draft.kind == .openAICompatible { TextField(text("field.models_path", "Models path"), text: $draft.modelsPath) }
                Button(text("provider.load_models", "Load / Refresh models")) { onLoadModels(draft) }
                if let models = model.discoveredModels[draft.id], !models.isEmpty {
                    Menu(text("provider.use_loaded_model", "Use a loaded model")) { ForEach(models, id: \.self) { modelID in
                        Button(modelID) { if draft.stt != nil { draft.stt?.model = modelID } else { draft.ttt?.model = modelID } }
                    }}
                }
                if let message = model.modelDiscoveryError(for: draft.id) {
                    Text(message).font(.caption).foregroundStyle(.orange)
                }
                }
            }
            if draft.kind != .anthropic { Section(text("provider.capabilities", "Capabilities")) {
                Toggle(text("provider.speech_to_text", "Speech to text"), isOn: Binding(get: { draft.stt != nil }, set: { $0 ? (draft.stt = STTCapability()) : (draft.stt = nil) }))
                if draft.stt != nil {
                    TextField(text("field.stt_route", "STT route"), text: Binding(get: { draft.stt?.path ?? "" }, set: { draft.stt?.path = $0 })).disabled(draft.kind == .openAI)
                    TextField(text("field.stt_model", "STT model"), text: Binding(get: { draft.stt?.model ?? "" }, set: { draft.stt?.model = $0 }))
                    Picker(
                        text("field.stt_upload_format", "Audio upload format"),
                        selection: Binding(
                            get: { draft.stt?.uploadFormat ?? .wav },
                            set: { draft.stt?.uploadFormat = $0 }
                        )
                    ) {
                        ForEach(AudioUploadFormat.allCases) { format in
                            VStack(alignment: .leading) {
                                Text(format.title(locale: model.interfaceLocale))
                                Text(format.description(locale: model.interfaceLocale))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .tag(format)
                        }
                    }
                    .pickerStyle(.radioGroup)
                    Text(text("stt_upload_format.compatibility_hint", "Format support varies by endpoint. When in doubt, choose WAV."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Toggle(text("provider.text_cleanup", "Text cleanup"), isOn: Binding(get: { draft.ttt != nil }, set: { $0 ? (draft.ttt = TTTCapability()) : (draft.ttt = nil) }))
                if draft.ttt != nil {
                    TextField(text("field.ttt_route", "TTT route"), text: Binding(get: { draft.ttt?.path ?? "" }, set: { draft.ttt?.path = $0 })).disabled(draft.kind == .openAI)
                    TextField(text("field.ttt_model", "TTT model"), text: Binding(get: { draft.ttt?.model ?? "" }, set: { draft.ttt?.model = $0 }))
                    Picker(text("field.ttt_api_format", "TTT API format"), selection: Binding(get: { draft.ttt?.format ?? .responses }, set: { draft.ttt?.format = $0 })) { ForEach(CleanupAPIFormat.allCases) { Text($0.title(locale: model.interfaceLocale)).tag($0) } }
                }
            } }
            if let first = validation.first { Label(first.localizedProviderValidationTitle(locale: model.interfaceLocale), systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
        }
        .formStyle(.grouped)
        .settingsFormContentMargins()
    }

    private func text(_ key: String, _ fallback: String) -> String {
        EntrevoixLocalization.text(key, defaultValue: fallback, locale: model.interfaceLocale)
    }
}

private extension ProviderValidationIssue {
    func localizedProviderValidationTitle(locale: Locale) -> String {
        switch self {
        case .missingName: EntrevoixLocalization.text("provider.validation_name", defaultValue: "A provider name is required.", locale: locale)
        case .duplicateName: EntrevoixLocalization.text("provider.validation_duplicate", defaultValue: "Provider names must be unique.", locale: locale)
        case .invalidEndpoint: EntrevoixLocalization.text("provider.validation_endpoint", defaultValue: "Enter a valid http:// or https:// URL.", locale: locale)
        case .missingCapability: EntrevoixLocalization.text("provider.validation_capability", defaultValue: "Select at least one capability.", locale: locale)
        case .missingRoute: EntrevoixLocalization.text("provider.validation_route", defaultValue: "A route is required for each capability.", locale: locale)
        case .missingModel: EntrevoixLocalization.text("provider.validation_model", defaultValue: "A model is required.", locale: locale)
        case .missingHeaderName: EntrevoixLocalization.text("provider.validation_header", defaultValue: "An authentication header name is required.", locale: locale)
        case .missingAPIKey: EntrevoixLocalization.text("provider.validation_api_key", defaultValue: "An API key is required for this authentication mode.", locale: locale)
        }
    }
}

private extension AudioUploadFormat {
    func title(locale: Locale) -> String {
        switch self {
        case .wav:
            EntrevoixLocalization.text("stt_upload_format.wav", defaultValue: "WAV (lossless)", locale: locale)
        case .m4aAAC:
            EntrevoixLocalization.text("stt_upload_format.m4a_aac", defaultValue: "M4A (AAC, 32 kb/s)", locale: locale)
        }
    }

    func description(locale: Locale) -> String {
        switch self {
        case .wav:
            EntrevoixLocalization.text("stt_upload_format.wav.description", defaultValue: "Best compatibility and lossless audio, with the largest files.", locale: locale)
        case .m4aAAC:
            EntrevoixLocalization.text("stt_upload_format.m4a_aac.description", defaultValue: "Smallest files and faster uploads, with lossy compression and provider-dependent support.", locale: locale)
        }
    }
}
