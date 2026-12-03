import SwiftUI

@main
struct GameRoomApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        AudioSession.configure()
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .preferredColorScheme(.dark)
                .onAppear { Music.shared.enter(.menu) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { AudioSession.configure() }
        }
    }
}
