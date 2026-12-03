import AVFoundation
import Foundation

/// Background music.
/// - On the menus, one menu song loops (the player can choose which).
/// - At a table, a playlist plays: the built-in songs and/or the player's own songs.
/// - The music gets quieter while something is being said.
@MainActor
final class Music: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = Music()

    enum Place { case menu, table }

    /// Songs that come with the game (GameRoom/Music).
    let builtIn: [URL]
    /// Songs the player added, in the order they were added.
    @Published private(set) var songs: [URL] = []
    @Published private(set) var nowPlaying: URL?

    private var player: AVAudioPlayer?
    private var ducked = false
    private var order: [URL] = []
    private var place: Place = .menu
    /// The game's own songs folder (inside GameRoom/Music), when the table has one.
    private var soundtrack: String?

    /// Where added songs are copied, so they still work if the original file moves.
    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Music", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    override init() {
        builtIn = (Bundle.main.urls(forResourcesWithExtension: "m4a", subdirectory: "Music") ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        super.init()
        reload()
    }

    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        songs = files
            .filter { !$0.lastPathComponent.hasPrefix(".") }
            .sorted { (date($0) ?? .distantPast) < (date($1) ?? .distantPast) }
    }

    private func date(_ url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.creationDateKey]).creationDate
    }

    static func title(of url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
    }

    /// The song that loops on the menus.
    var menuSong: URL? {
        let name = GameSettings.shared.menuSong
        return builtIn.first { Self.title(of: $0) == name }
            ?? songs.first { Self.title(of: $0) == name }
            ?? builtIn.first
    }

    /// A game's own songs, for example the battle music in Battleship.
    func soundtrackSongs(_ folder: String) -> [URL] {
        (Bundle.main.urls(forResourcesWithExtension: "m4a", subdirectory: "Music/\(folder)") ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// What plays at a table.
    var playlist: [URL] {
        if let soundtrack, GameSettings.shared.gameSoundtracks {
            let songs = soundtrackSongs(soundtrack)
            if !songs.isEmpty { return songs }
        }
        var list: [URL] = []
        if GameSettings.shared.builtInMusic { list += builtIn }
        if GameSettings.shared.mySongs { list += songs }
        return list
    }

    // MARK: Where the player is

    /// Called by the menus and the table screens.
    func enter(_ newPlace: Place, soundtrack newSoundtrack: String? = nil) {
        guard newPlace != place || newSoundtrack != soundtrack || player == nil else { return }
        place = newPlace
        soundtrack = newPlace == .table ? newSoundtrack : nil
        player?.stop()
        player = nil
        order = []
        start()
    }

    func start() {
        guard GameSettings.shared.musicOn else { return }
        if player?.isPlaying == true { return }
        playNext()
    }

    func stop() {
        player?.stop()
        player = nil
        nowPlaying = nil
    }

    func skip() {
        player?.stop()
        player = nil
        if place == .menu { place = .table } // skipping on the menu starts the playlist
        playNext()
    }

    /// Plays one song now, then carries on with the playlist.
    func play(_ url: URL) {
        player?.stop()
        player = nil
        place = .table
        let rest = playlist.filter { $0 != url }
        order = [url] + (GameSettings.shared.shuffleMusic ? rest.shuffled() : rest)
        playNext()
    }

    private func playNext() {
        guard GameSettings.shared.musicOn else { return }
        if place == .menu {
            if let url = menuSong { startPlayer(url, loop: true) }
            return
        }
        if order.isEmpty {
            order = GameSettings.shared.shuffleMusic ? playlist.shuffled() : playlist
        }
        // Try each song once; skip files that won't play.
        while !order.isEmpty {
            let url = order.removeFirst()
            if startPlayer(url, loop: false) { return }
        }
        nowPlaying = nil
    }

    @discardableResult
    private func startPlayer(_ url: URL, loop: Bool) -> Bool {
        guard let p = try? AVAudioPlayer(contentsOf: url) else { return false }
        p.delegate = self
        p.numberOfLoops = loop ? -1 : 0
        p.volume = targetVolume
        player = p
        nowPlaying = url
        p.play()
        return true
    }

    // MARK: The player's own songs

    /// Copies songs picked in the Files app. Returns how many were added.
    @discardableResult
    func add(_ urls: [URL]) -> Int {
        var added = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var dest = Self.folder.appendingPathComponent(url.lastPathComponent)
            var n = 2
            while FileManager.default.fileExists(atPath: dest.path) {
                dest = Self.folder.appendingPathComponent("\(url.deletingPathExtension().lastPathComponent) \(n).\(url.pathExtension)")
                n += 1
            }
            if (try? FileManager.default.copyItem(at: url, to: dest)) != nil { added += 1 }
        }
        reload()
        return added
    }

    func remove(_ url: URL) {
        if nowPlaying == url { skip() }
        try? FileManager.default.removeItem(at: url)
        reload()
    }

    // MARK: Volume

    private var targetVolume: Float {
        Float(GameSettings.shared.musicVolume) * (ducked ? 0.35 : 1)
    }

    /// Quieter while the game is speaking.
    func setDucked(_ on: Bool) {
        guard on != ducked else { return }
        ducked = on
        player?.setVolume(targetVolume, fadeDuration: on ? 0.15 : 0.6)
    }

    /// Call after the volume slider moves.
    func volumeChanged() {
        player?.volume = targetVolume
    }

    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.playNext() }
    }
}
