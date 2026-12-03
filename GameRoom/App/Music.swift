import AVFoundation
import Foundation

/// Background music. The player adds their own songs (from the Files app) and they play
/// in a loop under the game. The music gets quieter while something is being said.
@MainActor
final class Music: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let shared = Music()

    /// Songs the player added, in the order they were added.
    @Published private(set) var songs: [URL] = []
    @Published private(set) var nowPlaying: URL?

    private var player: AVAudioPlayer?
    private var ducked = false
    private var order: [URL] = []

    /// Where added songs are copied, so they still work if the original file moves.
    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Music", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    override init() {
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
        if added > 0, player == nil { start() }
        return added
    }

    func remove(_ url: URL) {
        if nowPlaying == url { stop() }
        try? FileManager.default.removeItem(at: url)
        reload()
    }

    func start() {
        guard GameSettings.shared.musicOn, !songs.isEmpty else { return }
        if player?.isPlaying == true { return }
        order = GameSettings.shared.shuffleMusic ? songs.shuffled() : songs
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
        playNext()
    }

    func play(_ url: URL) {
        player?.stop()
        player = nil
        order = [url] + (GameSettings.shared.shuffleMusic ? songs.filter { $0 != url }.shuffled() : songs.filter { $0 != url })
        playNext()
    }

    private func playNext() {
        guard GameSettings.shared.musicOn else { return }
        if order.isEmpty { order = GameSettings.shared.shuffleMusic ? songs.shuffled() : songs }
        // Try each song once; skip files that won't play.
        for _ in 0..<order.count {
            let url = order.removeFirst()
            if let p = try? AVAudioPlayer(contentsOf: url) {
                p.delegate = self
                p.volume = targetVolume
                player = p
                nowPlaying = url
                p.play()
                return
            }
        }
        nowPlaying = nil
    }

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
