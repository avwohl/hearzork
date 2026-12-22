import SwiftUI
import UniformTypeIdentifiers

/// Game library: browse catalog, manage downloaded games, import files.
/// Supports full voice navigation for visually impaired users.
struct LibraryView: View {
    var voice: VoiceCoordinator

    @State private var localGames: [GameFile] = []
    @State private var catalogGames: [CatalogGame] = []
    @State private var showFilePicker = false
    @State private var showURLInput = false
    @State private var showAbout = false
    @State private var showProbe = false
    @State private var urlText = ""
    @State private var selectedGame: GameFile?
    @State private var didLoad = false
    @State private var errorMessage: String?
    @State private var downloader = GameDownloader()
    @State private var selectedTab = 0
    /// Shared reading-text size (same UserDefaults key the game console uses).
    @AppStorage("fontSize") private var fontSize: Double = 28

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                picker
                TabView(selection: $selectedTab) {
                    catalogTab.tag(0)
                    myGamesTab.tag(1)
                }
                #if os(iOS)
                .tabViewStyle(.page(indexDisplayMode: .never))
                #endif

                // Voice listening indicator
                if voice.voiceEnabled || voice.speechInput.errorMessage != nil {
                    voiceStatusBar
                }
            }
            .navigationTitle("HearZork")
            .toolbar { toolbarContent }
            .fileImporter(
                isPresented: $showFilePicker,
                allowedContentTypes: [.data],
                allowsMultipleSelection: true
            ) { result in
                handleImport(result)
            }
            .sheet(isPresented: $showURLInput) { urlInputSheet }
            .sheet(isPresented: $showAbout) { AboutView() }
            .sheet(isPresented: $showProbe, onDismiss: resumeLibrary) { AECProbeView(voice: voice) }
            .alert("Error", isPresented: .init(
                get: { (errorMessage ?? downloader.errorMessage) != nil },
                set: { if !$0 { errorMessage = nil; downloader.errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil; downloader.errorMessage = nil }
            } message: {
                Text(errorMessage ?? downloader.errorMessage ?? "")
            }
            #if os(iOS)
            .fullScreenCover(item: $selectedGame, onDismiss: resumeLibrary) { game in
                gameScreen(for: game)
            }
            #else
            .sheet(item: $selectedGame, onDismiss: resumeLibrary) { game in
                gameScreen(for: game)
                    .frame(minWidth: 600, minHeight: 400)
            }
            #endif
            .task {
                guard !didLoad, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
                didLoad = true
                await loadAll()
            }
            .accessibilityAction(.magicTap) { voice.speechOutput.stop() }
            .onDisappear { voice.stopLibraryLoop() }
        }
    }

    // MARK: - Tab picker

    private var picker: some View {
        Picker("View", selection: $selectedTab) {
            Text("Browse Games").tag(0)
            Text("My Games").tag(1)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .accessibilityLabel("Library sections")
    }

    // MARK: - Catalog tab

    private var catalogTab: some View {
        Group {
            if catalogGames.isEmpty {
                VStack(spacing: 16) {
                    ProgressView()
                    Text("Loading game catalog...")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                catalogList
            }
        }
    }

    private var catalogList: some View {
        List {
            let classics = catalogGames.filter { $0.category == "classic" }
            let community = catalogGames.filter { $0.category == "community" }

            if !classics.isEmpty {
                Section("Classics") {
                    ForEach(classics) { game in
                        catalogRow(game)
                    }
                }
            }
            if !community.isEmpty {
                Section("Community Favorites") {
                    ForEach(community) { game in
                        catalogRow(game)
                    }
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #endif
    }

    private func catalogRow(_ game: CatalogGame) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(game.title)
                    .font(.system(size: fontSize, weight: .semibold))
                Text(game.author)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(game.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    Text("V\(game.version)")
                        .font(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15))
                        .clipShape(Capsule())
                    Text(game.year)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(game.difficulty.capitalized)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            catalogAction(game)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(game.title) by \(game.author), \(game.year)")
        .accessibilityHint(game.isDownloaded ? "Double tap to play" : "Double tap to download")
    }

    @ViewBuilder
    private func catalogAction(_ game: CatalogGame) -> some View {
        if downloader.activeDownloads.contains(game.id) {
            ProgressView()
                .accessibilityLabel("Downloading")
        } else if game.isDownloaded {
            Button {
                launchCatalogGame(game)
            } label: {
                Image(systemName: "play.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play \(game.title)")
        } else {
            Button {
                Task { await downloadAndRefresh(game) }
            } label: {
                Image(systemName: "arrow.down.circle")
                    .font(.title2)
                    .foregroundStyle(.tint)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Download \(game.title)")
        }
    }

    // MARK: - My Games tab

    private var myGamesTab: some View {
        Group {
            if localGames.isEmpty {
                emptyState
            } else {
                gameList
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "book.closed")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("No Games Yet")
                .font(.title2)
            Text("Browse the catalog, import a file, or enter a URL")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 16) {
                Button("Browse Catalog") { selectedTab = 0 }
                    .buttonStyle(.borderedProminent)
                Button("Import File") { showFilePicker = true }
                    .buttonStyle(.bordered)
            }
        }
        .padding()
    }

    private var gameList: some View {
        List {
            ForEach(Array(localGames.enumerated()), id: \.element.id) { _, game in
                gameRow(game)
            }
        }
    }

    private func gameRow(_ game: GameFile) -> some View {
        Button {
            voice.stopLibraryLoop()
            selectedGame = game
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(game.displayName)
                        .font(.system(size: fontSize, weight: .semibold))
                    HStack(spacing: 12) {
                        Text("V\(game.version)")
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.15))
                            .clipShape(Capsule())
                        Text("Serial: \(game.serial)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Release \(game.release)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "play.fill")
                    .foregroundStyle(.tint)
            }
        }
        .accessibilityLabel("\(game.displayName), version \(game.version)")
        .accessibilityHint("Double tap to play")
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                deleteGame(game)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: - URL input sheet

    private var urlInputSheet: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Text("Enter the URL of a Z-machine story file (.z3, .z5, .z8)")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 20)

                TextField("https://example.com/game.z5", text: $urlText)
                    .font(.system(.body, design: .monospaced))
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Game URL")

                Button("Download") {
                    Task {
                        showURLInput = false
                        if let _ = await downloader.downloadFromURL(urlText) {
                            urlText = ""
                            loadLocalGames()
                            selectedTab = 1
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(urlText.isEmpty)

                Spacer()
            }
            .padding(.horizontal, 20)
            .navigationTitle("Load from URL")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showURLInput = false }
                }
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            HStack(spacing: 12) {
                Button {
                    fontSize = max(fontSize - 4, 12)
                } label: {
                    Image(systemName: "textformat.size.smaller")
                }
                .accessibilityLabel("Smaller text")

                Button {
                    fontSize = min(fontSize + 4, 72)
                } label: {
                    Image(systemName: "textformat.size.larger")
                }
                .accessibilityLabel("Larger text")

                Button {
                    Task { await toggleVoice() }
                } label: {
                    Image(systemName: voice.voiceEnabled ? "mic.fill" : "mic.slash")
                }
                .accessibilityLabel(voice.voiceEnabled ? "Voice mode on" : "Voice mode off")
                .accessibilityHint("Double tap to toggle voice navigation")

                Menu {
                    Button("Import File", systemImage: "doc.badge.plus") {
                        showFilePicker = true
                    }
                    Button("Load from URL", systemImage: "link") {
                        showURLInput = true
                    }
                    Divider()
                    Button("About HearZork", systemImage: "info.circle") {
                        showAbout = true
                    }
                    Button("Voice Diagnostics", systemImage: "waveform.badge.mic") {
                        voice.stopLibraryLoop()
                        showProbe = true
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add game or view info")
            }
        }
    }

    // MARK: - Game screen

    @ViewBuilder
    private func gameScreen(for game: GameFile) -> some View {
        GameScreen(game: game, voice: voice) {
            selectedGame = nil
        }
    }

    private func resumeLibrary() {
        guard voice.voiceEnabled else {
            voice.audio.shutdown()
            return
        }
        configureVoiceLoop()
        voice.startLibraryLoop()
    }

    // MARK: - Voice status bar

    private var voiceStatusBar: some View {
        HStack(spacing: 10) {
            Image(systemName: voice.isListening ? "waveform.circle.fill" : (voice.speechOutput.isSpeaking ? "speaker.wave.2.fill" : "mic.circle"))
                .font(.title3)
                .foregroundStyle(voice.isListening ? .green : (voice.speechOutput.isSpeaking ? .blue : .secondary))
                .symbolEffect(.pulse, isActive: voice.isListening)

            if let err = voice.speechInput.errorMessage {
                Text(err)
                    .font(.subheadline)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            } else if voice.isListening {
                Text(voice.speechInput.partialResult.isEmpty ? "Listening — speak a command..." : voice.speechInput.partialResult)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            } else if voice.speechOutput.isSpeaking {
                Text("Speaking...")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("Voice mode active")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(voice.speechInput.errorMessage ?? (voice.isListening ? "Listening for a command" : "Voice mode active"))
    }

    // MARK: - Voice navigation

    private func toggleVoice() async {
        if voice.voiceEnabled {
            voice.disableVoice()
        } else {
            let ok = await voice.enableVoice()
            if ok {
                configureVoiceLoop()
                voice.startLibraryLoop()
            }
        }
    }

    private func configureVoiceLoop() {
        voice.libraryLocalGames = localGames
        voice.libraryCatalogGames = catalogGames
        voice.onPlayGame = { [self] game in
            voice.stopLibraryLoop()
            selectedGame = game
        }
        voice.onSelectTab = { [self] tab in
            selectedTab = tab
        }
        voice.onDownloadGame = { [self] game, completion in
            Task {
                let ok = await downloader.download(game)
                if ok { loadLocalGames() }
                completion(ok)
            }
        }
        voice.onRefreshLocalGames = { [self] in
            loadLocalGames()
            voice.libraryLocalGames = localGames
        }
    }

    // MARK: - Actions

    private func loadAll() async {
        loadLocalGames()
        if let url = Bundle.main.url(forResource: "games", withExtension: "xml"),
           let data = try? Data(contentsOf: url) {
            catalogGames = GameCatalog().parse(data: data)
        }
        if voice.voiceEnabled, await voice.enableVoice(), selectedGame == nil, !showProbe {
            resumeLibrary()
        }
        let remote = await GameCatalog().fetch()
        if !remote.isEmpty {
            catalogGames = remote
            voice.libraryCatalogGames = remote
        }
    }

    private func downloadAndRefresh(_ game: CatalogGame) async {
        let ok = await downloader.download(game)
        if ok {
            loadLocalGames()
        }
    }

    private func launchCatalogGame(_ game: CatalogGame) {
        if let local = localGames.first(where: { $0.url.lastPathComponent == game.filename }) {
            voice.stopLibraryLoop()
            selectedGame = local
        } else {
            if let parsed = parseGameFile(game.localURL) {
                voice.stopLibraryLoop()
                selectedGame = parsed
            }
        }
    }

    private func loadLocalGames() {
        let dir = GameStorage.gamesDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil
        ) else { return }

        localGames = files.compactMap { url -> GameFile? in
            let ext = url.pathExtension.lowercased()
            guard (ext.hasPrefix("z") && ext.count <= 2) || ["zblorb", "zlb", "blorb"].contains(ext) else { return nil }
            return parseGameFile(url)
        }.sorted { $0.displayName < $1.displayName }
        voice.libraryLocalGames = localGames
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                guard url.startAccessingSecurityScopedResource() else { continue }
                defer { url.stopAccessingSecurityScopedResource() }
                let dest = GameStorage.gamesDirectory.appendingPathComponent(url.lastPathComponent)
                do {
                    if FileManager.default.fileExists(atPath: dest.path) {
                        try FileManager.default.removeItem(at: dest)
                    }
                    try FileManager.default.copyItem(at: url, to: dest)
                } catch {
                    errorMessage = "Failed to import \(url.lastPathComponent): \(error.localizedDescription)"
                }
            }
            loadLocalGames()
            selectedTab = 1
        case .failure(let error):
            errorMessage = "Import failed: \(error.localizedDescription)"
        }
    }

    private func deleteGame(_ game: GameFile) {
        try? FileManager.default.removeItem(at: game.url)
        loadLocalGames()
    }

    private func parseGameFile(_ url: URL) -> GameFile? {
        guard let data = try? Data(contentsOf: url),
              let memory = try? Memory(storyData: data) else { return nil }
        let header = Header(memory)
        let name = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
        return GameFile(
            url: url,
            displayName: name.prefix(1).uppercased() + name.dropFirst(),
            version: memory.version,
            release: Int(header.releaseNumber),
            serial: header.serialNumber
        )
    }

    static var gamesDirectory: URL { GameStorage.gamesDirectory }
}

// MARK: - GameFile model

struct GameFile: Identifiable, Sendable {
    let id = UUID()
    let url: URL
    let displayName: String
    let version: Int
    let release: Int
    let serial: String
}

// MARK: - Game screen wrapper

struct GameScreen: View {
    @State private var vm: GameViewModel
    let game: GameFile
    var voice: VoiceCoordinator
    let onDismiss: () -> Void

    init(game: GameFile, voice: VoiceCoordinator, onDismiss: @escaping () -> Void) {
        self.game = game
        self.voice = voice
        self.onDismiss = onDismiss
        _vm = State(initialValue: GameViewModel(voice: voice))
    }

    var body: some View {
        NavigationStack {
            ConsoleView(vm: vm)
                .navigationTitle(vm.gameName)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Library") {
                            vm.stopGame()
                            onDismiss()
                        }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        HStack(spacing: 12) {
                            Button {
                                vm.fontSize = max(vm.fontSize - 4, 12)
                            } label: {
                                Image(systemName: "textformat.size.smaller")
                            }
                            .accessibilityLabel("Smaller text")

                            Button {
                                vm.fontSize = min(vm.fontSize + 4, 72)
                            } label: {
                                Image(systemName: "textformat.size.larger")
                            }
                            .accessibilityLabel("Larger text")

                            Button {
                                Task {
                                    await vm.setVoiceMode(!vm.voiceMode)
                                }
                            } label: {
                                Image(systemName: vm.voiceMode ? "mic.fill" : "mic.slash")
                            }
                            .accessibilityLabel(vm.voiceMode ? "Voice mode on" : "Voice mode off")
                            .accessibilityHint("Double tap to toggle voice mode")

                            Menu {
                                fontSizeControls
                                Divider()
                                Toggle("Show Console", isOn: Binding(
                                    get: { vm.showConsole },
                                    set: { visible in
                                        vm.showConsole = visible
                                        if !visible { vm.speechOutput.isEnabled = true }
                                    }
                                )).disabled(!vm.voiceMode)
                                Toggle("Speech Output", isOn: Binding(
                                    get: { vm.speechOutput.isEnabled },
                                    set: { enabled in
                                        vm.speechOutput.isEnabled = enabled
                                        if !enabled { vm.showConsole = true }
                                    }
                                ))
                            } label: {
                                Image(systemName: "gearshape")
                            }
                            .accessibilityLabel("Settings")
                        }
                    }
                }
        }
        .task {
            guard vm.gameName.isEmpty else { return }
            vm.onReturnToLibrary = onDismiss
            if voice.voiceEnabled { await vm.setVoiceMode(true) }
            guard !Task.isCancelled else { return }
            do {
                try vm.loadGame(from: game.url)
            } catch {
                await voice.speak("Cannot open the game.")
                onDismiss()
            }
        }
        .onDisappear { vm.stopGame() }
    }

    @ViewBuilder
    private var fontSizeControls: some View {
        Button("Bigger Text") {
            vm.fontSize = min(vm.fontSize + 4, 72)
        }
        Button("Smaller Text") {
            vm.fontSize = max(vm.fontSize - 4, 12)
        }
        Divider()
        Text("Size: \(Int(vm.fontSize))pt")
    }
}
