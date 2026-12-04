import SwiftUI

@main
struct GameRoomApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        AudioSession.configure()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                // `-shot chess` opens a set game, for the App Store screenshots.
                if let shot = UserDefaults.standard.string(forKey: "shot") {
                    TableView(model: TableModel(screenshot: shot))
                } else {
                    HomeView()
                }
            }
                .preferredColorScheme(.dark)
                .onAppear {
                    Music.shared.enter(.menu)
                    if GameSettings.shared.voice == .kokoro { KokoroVoice.shared.warmUp() }
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { AudioSession.configure() }
        }
    }
}
