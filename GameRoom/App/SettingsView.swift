import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("playerName") private var playerName = "You"
    @AppStorage("voice") private var voice: GameSettings.Voice = .automatic
    @AppStorage("speechRate") private var speechRate = 0.5
    @AppStorage("kokoroVoice") private var kokoroVoice = "bm_lewis"
    @ObservedObject private var kokoro = KokoroVoice.shared
    @State private var confirmRemoveKokoro = false
    @AppStorage("effectsVolume") private var effectsVolume = 0.8
    @AppStorage("voiceVolume") private var voiceVolume = 1.0
    @AppStorage("botSpeed") private var botSpeed: GameSettings.BotSpeed = .normal
    @AppStorage("verboseBots") private var verboseBots = false
    @AppStorage("mixWithOtherApps") private var mixWithOtherApps = true
    @AppStorage("soundTheme") private var soundTheme: SoundTheme = .steel

    @ViewBuilder
    private var kokoroControls: some View {
        switch kokoro.state {
        case .notInstalled:
            Button("Download Kokoro voice") { kokoro.download() }
        case .downloading(let part):
            Text("Downloading, \(Int(part * 100)) percent")
                .accessibilityAddTraits(.updatesFrequently)
        case .failed(let why):
            Text(why)
            Button("Try again") { kokoro.download() }
        case .installed:
            Picker("Voice", selection: $kokoroVoice) {
                ForEach(KokoroVoice.voices) { Text($0.name).tag($0.id) }
            }
            .onChange(of: kokoroVoice) { _, _ in
                sample()
                kokoro.warmUp()
            }
            Button("Hear this voice") { sample() }
            Button("Remove Kokoro voice", role: .destructive) { confirmRemoveKokoro = true }
        }
    }

    private func sample() {
        let name = KokoroVoice.choice.name.components(separatedBy: ",").first ?? "Kokoro"
        KokoroVoice.shared.say("Hi, I'm \(name). Your turn. Roll 6 dice, or fire at B7.", interrupt: true)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Your name", text: $playerName)
                        .textInputAutocapitalization(.words)
                } header: {
                    Text("Your name at the table")
                } footer: {
                    Text("Leave it as You and the game says \"Your turn\".")
                }

                Section {
                    Picker("Read game events with", selection: $voice) {
                        ForEach(GameSettings.Voice.allCases) { Text($0.label).tag($0) }
                    }
                    if voice != .off {
                        let who = voice == .kokoro ? "Kokoro" : "iPhone"
                        Slider(value: $speechRate, in: 0.2...0.9) { Text("\(who) voice speed") }
                            .accessibilityValue("\(Int(speechRate * 100)) percent")
                        Slider(value: $voiceVolume, in: 0...1) { Text("\(who) voice volume") }
                            .accessibilityValue("\(Int(voiceVolume * 100)) percent")
                    }
                } header: {
                    Text("Speech")
                } footer: {
                    Text(voice == .kokoro
                         ? "Kokoro reads game events in its own voice. VoiceOver still reads the buttons."
                         : "With VoiceOver on, the game uses your VoiceOver voice and speed.")
                }

                if voice == .kokoro {
                    Section {
                        kokoroControls
                    } header: {
                        Text("Kokoro voice")
                    } footer: {
                        Text("Kokoro is a free voice made on your phone. It needs a one-time download of about 340 megabytes, then works offline.")
                    }
                }

                Section {
                    Slider(value: $effectsVolume, in: 0...1) { Text("Sound effects volume") }
                        .accessibilityValue("\(Int(effectsVolume * 100)) percent")
                        .onChange(of: effectsVolume) { _, _ in Effects.shared.play(.diceThrow) }
                    Toggle("Let other apps keep playing", isOn: $mixWithOtherApps)
                        .onChange(of: mixWithOtherApps) { _, _ in AudioSession.configure() }
                } header: {
                    Text("Sound")
                } footer: {
                    Text("Keeps Spotify, Apple Music or a podcast playing under the game.")
                }

                Section {
                    Picker("Jingle style", selection: $soundTheme) {
                        ForEach(SoundTheme.allCases) { Text($0.label).tag($0) }
                    }
                    .onChange(of: soundTheme) { _, theme in Effects.shared.play(file: theme.win) }
                    Button("Hear win") { Effects.shared.play(file: soundTheme.win) }
                    Button("Hear lose") { Effects.shared.play(file: soundTheme.lose) }
                    Button("Hear Farkle") { Effects.shared.play(file: soundTheme.bust) }
                } header: {
                    Text("Win and lose sounds")
                } footer: {
                    Text("Choosing a style plays its win sound.")
                }

                Section {
                    Picker("Bot speed", selection: $botSpeed) {
                        ForEach(GameSettings.BotSpeed.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("Say every die bots pick up", isOn: $verboseBots)
                } header: {
                    Text("Bots")
                }
            }
            .navigationTitle("Settings")
            .confirmationDialog("Remove the Kokoro voice?", isPresented: $confirmRemoveKokoro, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { kokoro.remove() }
                Button("Keep it", role: .cancel) {}
            } message: {
                Text("This frees about 340 megabytes. You can download it again later.")
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

/// Pick your own songs to play under the games.
struct MusicView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var music = Music.shared
    @AppStorage("musicOn") private var musicOn = true
    @AppStorage("shuffleMusic") private var shuffleMusic = true
    @AppStorage("musicVolume") private var musicVolume = 0.35
    @AppStorage("builtInMusic") private var builtInMusic = true
    @AppStorage("mySongs") private var mySongs = true
    @AppStorage("gameSoundtracks") private var gameSoundtracks = true
    @AppStorage("menuSong") private var menuSong = "Coffee House Bump"
    @State private var picking = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Play music", isOn: $musicOn)
                        .onChange(of: musicOn) { _, on in on ? music.start() : music.stop() }
                    Toggle("Shuffle", isOn: $shuffleMusic)
                    Slider(value: $musicVolume, in: 0...1) { Text("Music volume") }
                        .accessibilityValue("\(Int(musicVolume * 100)) percent")
                        .onChange(of: musicVolume) { _, _ in music.volumeChanged() }
                    if let now = music.nowPlaying {
                        Text("Now playing: \(Music.title(of: now))")
                        Button("Next song") { music.skip() }
                    }
                }

                Section {
                    Picker("Menu song", selection: $menuSong) {
                        ForEach(music.builtIn + music.songs, id: \.self) { url in
                            Text(Music.title(of: url)).tag(Music.title(of: url))
                        }
                    }
                    .onChange(of: menuSong) { _, _ in
                        Music.shared.stop()
                        Music.shared.enter(.menu)
                    }
                    Toggle("Play built-in songs at tables", isOn: $builtInMusic)
                    Toggle("Play my songs at tables", isOn: $mySongs)
                    Toggle("Games play their own music", isOn: $gameSoundtracks)
                } header: {
                    Text("What plays")
                } footer: {
                    Text("The menu song loops on the menus. At a table, the songs you turn on here play one after another. Some games, like Battleship, have their own music.")
                }

                Section {
                    ForEach(music.builtIn, id: \.self) { url in
                        Button(Music.title(of: url)) { music.play(url) }
                            .accessibilityHint("Plays this song.")
                    }
                } header: {
                    Text("Built-in songs")
                }

                Section {
                    Button("Add songs from Files") { picking = true }
                    if let message { Text(message).foregroundStyle(.secondary) }
                    if music.songs.isEmpty {
                        Text("No songs yet. Add MP3, M4A or WAV files from the Files app, iCloud Drive or a downloaded album.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(music.songs, id: \.self) { url in
                        Button(Music.title(of: url)) { music.play(url) }
                            .accessibilityHint("Plays this song.")
                            .accessibilityAction(named: "Remove") { music.remove(url) }
                    }
                    .onDelete { offsets in
                        for i in offsets { music.remove(music.songs[i]) }
                    }
                } header: {
                    Text("Your songs")
                } footer: {
                    Text("To remove a song, swipe up or down with VoiceOver and choose Remove, or swipe it left.")
                }
            }
            .navigationTitle("Music")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
                if case .success(let urls) = result {
                    let n = music.add(urls)
                    message = n == 1 ? "Added 1 song." : "Added \(n) songs."
                    UIAccessibility.post(notification: .announcement, argument: message)
                }
            }
        }
    }
}
