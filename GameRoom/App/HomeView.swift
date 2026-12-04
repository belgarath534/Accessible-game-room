import SwiftUI

/// The game list, the first screen.
struct HomeView: View {
    @State private var showSettings = false
    @State private var showMusic = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(Catalog.games.filter(\.isReady)) { info in
                        NavigationLink {
                            SetupView(info: info)
                        } label: {
                            GameRow(info: info)
                        }
                    }
                } header: {
                    Text("Games")
                }

                let soon = Catalog.games.filter { !$0.isReady }
                if !soon.isEmpty {
                    Section {
                        ForEach(soon) { info in
                            GameRow(info: info)
                                .foregroundStyle(.secondary)
                                .accessibilityLabel("\(info.title), coming soon. \(info.summary)")
                        }
                    } header: {
                        Text("Coming soon")
                    }
                }
            }
            .navigationTitle("Game Room")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showMusic = true } label: { Label("Music", systemImage: "music.note") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .sheet(isPresented: $showMusic) { MusicView() }
        }
    }
}

private struct GameRow: View {
    let info: GameInfo
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(info.title).font(.headline)
            Text(info.summary).font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

/// Choose how many bots, then sit down. Games that save can also be continued.
struct SetupView: View {
    let info: GameInfo
    @State private var bots: Int
    @State private var table: TableLaunch?
    @State private var showRules = false
    @State private var saved: SavedGame?
    @State private var confirmNew = false
    @State private var confirmDelete = false
    @State private var loadFailed = false

    /// What to open: a new game, or a saved one already played back.
    struct TableLaunch: Identifiable {
        let id = UUID()
        let model: @MainActor () -> TableModel
    }

    init(info: GameInfo) {
        self.info = info
        _bots = State(initialValue: max(1, min(3, info.maxPlayers - 1)))
    }

    var body: some View {
        Form {
            if let saved {
                Section {
                    Button("Continue saved game") { continueGame(saved) }
                        .font(.headline)
                        .accessibilityHint(savedWords(saved))
                    Button("Delete saved game", role: .destructive) { confirmDelete = true }
                } header: {
                    Text("Saved game")
                } footer: {
                    Text(savedWords(saved))
                }
            }

            Section {
                // Blackjack can be played alone against the dealer, so it allows 0 bots.
                Stepper(value: $bots, in: max(0, info.minPlayers - 1)...(info.maxPlayers - 1)) {
                    Text("Bots: \(bots)")
                }
                .accessibilityValue("\(bots) bots")
                Button(saved == nil ? "Start game" : "Start a new game") {
                    if saved == nil { startNew() } else { confirmNew = true }
                }
                .font(.headline)
            } header: {
                Text("Play on this phone")
            } footer: {
                if info.canSave { Text("This game saves after every move. Leave any time and continue later.") }
            }

            Section {
                Button("How to play") { showRules = true }
            }
        }
        .navigationTitle(info.title)
        .onAppear(perform: reloadSave)
        .fullScreenCover(item: $table, onDismiss: reloadSave) { launch in
            TableView(model: launch.model())
        }
        .sheet(isPresented: $showRules) { RulesView(info: info) }
        .confirmationDialog("Start a new game? Your saved game will be deleted.", isPresented: $confirmNew, titleVisibility: .visible) {
            Button("Start a new game", role: .destructive) { startNew() }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete your saved game?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                SaveStore.standard.delete(info.id)
                reloadSave()
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("The saved game couldn't be opened.", isPresented: $loadFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("It may be from an older version of the app. It has been deleted.")
        }
    }

    private func reloadSave() {
        saved = info.canSave ? SaveStore.standard.load(info.id) : nil
    }

    private func startNew() {
        let info = info, bots = bots
        table = TableLaunch { TableModel(info: info, botCount: bots) }
    }

    private func continueGame(_ saved: SavedGame) {
        guard let game = saved.restore() else {
            SaveStore.standard.delete(info.id)
            reloadSave()
            loadFailed = true
            return
        }
        let info = info
        table = TableLaunch { TableModel(info: info, saved: saved, game: game) }
    }

    private func savedWords(_ saved: SavedGame) -> String {
        let when = saved.savedAt.formatted(date: .abbreviated, time: .shortened)
        return "With \(spokenList(saved.seats.map(\.name))). Saved \(when)."
    }
}

struct RulesView: View {
    let info: GameInfo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(info.rules.split(separator: "\n").enumerated()), id: \.offset) { _, paragraph in
                        Text(String(paragraph))
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("How to play \(info.title)")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
