# Accessible Game Room

Board, card and dice games for everyone, built for VoiceOver first. Play against bots on your phone. Pick your own music to play while you play.

## Games

- **Farkle**: ready to play against 1 to 5 bots.
- **Uno**: ready to play against 1 to 5 bots, with Say Uno and catching players who forget.
- **Uno No Mercy**: the 168-card version. Stacking, 7 swaps, 0 passes, Skip Everyone, Discard All, Color Roulette, draw until you can play, and the 25-card mercy rule.
- **Yahtzee**: full score card, upper bonus, Yahtzee bonus and joker rules, against 1 to 5 bots.
- **Battleship**: against a smart bot, with its own battle soundtrack, cannon fire, splashes and explosions. Aim with a row button then a column button, or swipe up or down on a row with VoiceOver and fire at a square right away. Place your ships yourself or shuffle them, and turn on Easier enemy if you like.
- **Crazy Eights**: match the suit or rank, eights are wild. Against 1 to 5 bots.
- **Go Fish**: ask for ranks and collect books of four. Bots remember what everyone asked for. With VoiceOver, swipe up or down on a rank to ask a player right away.
- **Blackjack**: 10 hands against the dealer, alone or with up to 4 bots at the table. Hit, stand and double down. The chips are only for the game.
- **Connect Four**: against a bot that looks 6 moves ahead, or an easier one. It warns you when someone can win next move, since sighted players see that at a glance.
- **Monopoly**: the classic board with 2 to 6 players. Buy, auction, build houses and hotels, mortgage, and trade with bots. Swipe up or down on Manage properties to build or mortgage right away. Before you start, choose a full game or a short game of 20 rounds. It has its own jazz and ragtime music.
- **Spades**: you and your partner against two bots. Bid your tricks; spades are trump.
- **Hearts**: pass 3 cards, dodge the hearts and the queen of spades, or shoot the moon.
- **Dominoes**: a double-six set with 2 to 4 players. The plain draw game, or All Fives scoring.
- **Chess**: against an easy, medium or hard bot. Made for learning: every move tells you what it captures, if it gives check, and if your piece could be taken there. Suggest a move tells you a good move.
- **Werewolf**: 5 to 10 players with bots that reason from votes, accusations and seer claims. You might be a villager, a werewolf, the seer or the doctor. Horror music and night sounds.
- Planned for a later version: Goalball, and online play with friends.

## How it plays

- Everything that happens is spoken (through VoiceOver when it's on, otherwise the iPhone voice) and has a sound: dice, cards, chips, coins.
- Or pick the Kokoro voice in Settings: a free, natural voice like Lewis, made on the phone. It downloads once (about 340 MB) and then works offline.
- Every game saves after every move. Leave a long game of Uno or Monopoly any time, and choose Continue saved game next time.
- Each thing you can do is one big button. Kept dice say "selected".
- Two-finger double tap (Magic Tap) reads the status. The two-finger scrub asks to leave the table.
- Scores, Describe table, Repeat and Game log buttons on every table.
- Keyboard: 1 to 6 pick dice, R rolls, B banks, K keeps the best dice, S reads the status. In Uno: D draws, U says Uno, Return plays a drawn card, P keeps it.
- Music: 13 built-in songs (jazz, bossa nova, lofi, funk), a menu song you choose, and your own songs from the Files app. The music gets quieter while the game talks. You can also let Spotify or Apple Music keep playing under the game.

## What's in here

- `GameRoom/Core/`: the games' rules and bots. Plain Swift, so it also builds and tests on Linux and macOS.
  - `Table.swift`: what every game provides: actions (buttons), events (speech and sounds), status and scores.
  - `Farkle.swift`: the first game.
  - `Catalog.swift`: the game list. Add new games here.
- `GameRoom/App/`: the iPhone app (SwiftUI): screens, speech, sound effects and music.
- `GameRoom/Sounds/`: sound effects (CC0, see CREDITS.md). Which file plays for what, and the five jingle styles, are set in `GameRoom/App/Sound.swift`.
- `GameRoom/Music/`: built-in songs (CC0, see CREDITS.md).
- `Tests/GameRoomSim/`: plays thousands of bot-only games and checks the rules. Run `swift run -c release GameRoomSim`.
- `project.yml`: the Xcode project, made with XcodeGen (`brew install xcodegen && xcodegen generate`).

## Building

- **GitHub Actions** (`.github/workflows/ios-check.yml`) play-tests the games and builds the app on every push.
- **iOS release** (`.github/workflows/ios-release.yml`): run by hand from the Actions tab. Registers the bundle ID, builds, signs and uploads to TestFlight, the same way Accessible Backrooms does. It needs two secrets in this repository: `PRIVATE_REPO_TOKEN` (reads the App Store key from `iOS-certificates`) and `APP_STORE_CONNECT_ISSUER_ID`. The app must exist in App Store Connect once (Apps > + > New App).
- **Codemagic** (`codemagic.yaml`): "Game Room check" does the same check as GitHub Actions.
- Bundle ID: `com.accessiblegameroom.app`.

## App Store

- Store text is in `store/`. The privacy policy and support page are in `docs/`. They are served by the Cloudflare Worker `accessible-game-room` (`tools/site-worker.js`, made from `docs/`).
- Run **iOS release** first, then **App Store** from Actions. It takes the screenshots on iPhone and iPad simulators, sends the store text, age rating, price and screenshots, and picks the newest build. Turn on "submit" to send it to Apple for review.
