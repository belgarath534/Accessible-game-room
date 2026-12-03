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

                Section {
                    ForEach(Catalog.games.filter { !$0.isReady }) { info in
                        GameRow(info: info)
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("\(info.title), coming soon. \(info.summary)")
                    }
                } header: {
                    Text("Coming soon")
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

/// Choose how many bots, then sit down.
struct SetupView: View {
    let info: GameInfo
    @State private var bots: Int
    @State private var playing = false
    @State private var showRules = false

    init(info: GameInfo) {
        self.info = info
        _bots = State(initialValue: max(1, min(3, info.maxPlayers - 1)))
    }

    var body: some View {
        Form {
            Section {
                Stepper(value: $bots, in: max(1, info.minPlayers - 1)...(info.maxPlayers - 1)) {
                    Text("Bots: \(bots)")
                }
                .accessibilityValue("\(bots) bots")
                Button("Start game") { playing = true }
                    .font(.headline)
            } header: {
                Text("Play on this phone")
            }

            Section {
                Text("Online tables with friends are coming soon.")
                    .foregroundStyle(.secondary)
            } header: {
                Text("Online")
            }

            Section {
                Button("How to play") { showRules = true }
            }
        }
        .navigationTitle(info.title)
        .fullScreenCover(isPresented: $playing) {
            TableView(model: TableModel(info: info, botCount: bots))
        }
        .sheet(isPresented: $showRules) { RulesView(info: info) }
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
