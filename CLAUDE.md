# Notes for working on this repo

- Native iPhone app in SwiftUI. Game rules live in `GameRoom/Core` (no UIKit/SwiftUI there) so `swift run -c release GameRoomSim` can test them on Linux.
- New games follow the `TableGame` protocol in `Table.swift` and get added to `Catalog.swift`. The screen is generic: it shows `actions()` as buttons and speaks `GameEvent`s, so a new game normally needs no new UI.
- Add bot-only play tests for every new game in `Tests/GameRoomSim/main.swift`.
- The Xcode project is generated from `project.yml` (XcodeGen). Don't commit an `.xcodeproj`.
- Accessibility first: every change must work with VoiceOver, with no visual-only information.
- Write user-facing text in plain, short sentences.
- The app is free, always: no coins, no paywalls, no forced ads, no subscriptions. Never add anything that charges to play.
- No gambling games, not even with pretend chips or money (Blackjack, poker, slots, roulette, betting). Apple counts them as simulated gambling, which an individual developer account can't publish. Blackjack was taken out of 1.0 for this.
