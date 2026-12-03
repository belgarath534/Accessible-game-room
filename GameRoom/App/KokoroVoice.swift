import AVFoundation
import Foundation
import SherpaOnnx
import UIKit

/// Kokoro: a free, natural voice that runs on the phone, with no internet once it's downloaded.
/// Its files (about 340 MB) download only for players who choose it in Settings.
@MainActor
final class KokoroVoice: ObservableObject {
    static let shared = KokoroVoice()

    struct Choice: Identifiable, Hashable {
        let id: String
        let name: String
        /// The speaker number inside the voice file.
        let sid: Int
    }

    static let voices: [Choice] = [
        Choice(id: "bm_lewis", name: "Lewis, British man", sid: 10),
        Choice(id: "bm_george", name: "George, British man", sid: 9),
        Choice(id: "bf_emma", name: "Emma, British woman", sid: 7),
        Choice(id: "bf_isabella", name: "Isabella, British woman", sid: 8),
        Choice(id: "am_adam", name: "Adam, American man", sid: 5),
        Choice(id: "am_michael", name: "Michael, American man", sid: 6),
        Choice(id: "af_bella", name: "Bella, American woman", sid: 1),
        Choice(id: "af_nicole", name: "Nicole, American woman", sid: 2),
        Choice(id: "af_sarah", name: "Sarah, American woman", sid: 3),
        Choice(id: "af_sky", name: "Sky, American woman", sid: 4),
        Choice(id: "af", name: "Kokoro, American woman", sid: 0),
    ]

    /// Where the app downloads the voice from: a release in this app's own GitHub repository.
    private static let baseURL = URL(string: "https://github.com/belgarath534/Accessible-game-room/releases/download/kokoro-voice-1/")!
    /// Each file and roughly how much of the download it is, for the progress number.
    private static let files: [(name: String, share: Double)] = [
        ("tokens.txt", 0.0), ("voices.bin", 0.02), ("lexicon-en-us.txt", 0.02), ("model.onnx", 0.96),
    ]

    enum State: Equatable {
        case notInstalled
        case downloading(Double)
        case installed
        case failed(String)
    }

    @Published private(set) var state: State = .notInstalled

    private let engine = KokoroEngine()
    private let audio = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var format: AVAudioFormat?
    /// Lines still being made or played.
    private var pending = 0
    /// Goes up each time speech is cut off, so late results from before are dropped.
    private var round = 0
    private var downloadTask: Task<Void, Never>?

    private init() {
        state = Self.filesPresent ? .installed : .notInstalled
        audio.attach(player)
    }

    var isReady: Bool { state == .installed }
    var isSpeaking: Bool { pending > 0 }

    static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Kokoro", isDirectory: true)
    }

    private static var filesPresent: Bool {
        files.allSatisfy { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.name).path) }
    }

    static var choice: Choice {
        voices.first { $0.id == GameSettings.shared.kokoroVoice } ?? voices[0]
    }

    // MARK: Download

    func download() {
        guard downloadTask == nil else { return }
        state = .downloading(0)
        downloadTask = Task {
            do {
                try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                var done = 0.0
                for file in Self.files {
                    let target = Self.folder.appendingPathComponent(file.name)
                    if !FileManager.default.fileExists(atPath: target.path) {
                        try await fetch(file.name, to: target) { [weak self] part in
                            self?.state = .downloading(done + part * file.share)
                        }
                    }
                    done += file.share
                    state = .downloading(done)
                }
                var folder = Self.folder
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try? folder.setResourceValues(values)
                state = .installed
                announce("Kokoro voice is ready.")
                warmUp()
            } catch {
                state = .failed("The download didn't finish. Check your internet and try again.")
                announce("The Kokoro download didn't finish.")
            }
            downloadTask = nil
        }
    }

    private func fetch(_ name: String, to target: URL, progress: @escaping (Double) -> Void) async throws {
        let url = Self.baseURL.appendingPathComponent(name)
        let temp: URL = try await withCheckedThrowingContinuation { cont in
            let task = URLSession.shared.downloadTask(with: url) { location, response, error in
                if let error { cont.resume(throwing: error); return }
                guard let location, (response as? HTTPURLResponse)?.statusCode == 200 else {
                    cont.resume(throwing: URLError(.badServerResponse)); return
                }
                // The file is removed when this returns, so move it first.
                let keep = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                do {
                    try FileManager.default.moveItem(at: location, to: keep)
                    cont.resume(returning: keep)
                } catch {
                    cont.resume(throwing: error)
                }
            }
            task.resume()
            Task { @MainActor in
                while task.state == .running {
                    progress(task.progress.fractionCompleted)
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
        }
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: temp, to: target)
    }

    func remove() {
        stop()
        engine.unload()
        try? FileManager.default.removeItem(at: Self.folder)
        state = .notInstalled
    }

    // MARK: Speaking

    /// Loads the voice ahead of time, so the first line isn't slow.
    func warmUp() {
        guard isReady else { return }
        engine.load(folder: Self.folder)
        engine.prepare(sid: Self.choice.sid, speed: Self.speed)
    }

    private static var speed: Float { Float(0.6 + GameSettings.shared.speechRate) }

    func say(_ text: String, interrupt: Bool) {
        guard isReady else { return }
        if interrupt { stop() }
        let myRound = round
        let sid = Self.choice.sid
        let speed = Self.speed
        let lines = Self.sentences(in: text)
        pending += lines.count
        engine.load(folder: Self.folder)
        for line in lines {
            engine.speak(line, sid: sid, speed: speed) { [weak self] samples, rate in
                Task { @MainActor in self?.play(samples, rate: rate, round: myRound) }
            }
        }
    }

    func stop() {
        round += 1
        pending = 0
        player.stop()
    }

    private func play(_ samples: [Float], rate: Int, round myRound: Int) {
        guard myRound == round else { return }
        guard !samples.isEmpty, startAudio(rate: rate), let format,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)) else {
            finishedOne(round: myRound)
            return
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        let out = buffer.floatChannelData![0]
        for i in 0..<samples.count { out[i] = Self.louder(samples[i]) }
        player.volume = Float(GameSettings.shared.voiceVolume)
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in self?.finishedOne(round: myRound) }
        }
        if !player.isPlaying { player.play() }
    }

    /// Kokoro speaks about 10 decibels quieter than the music and the iPhone voice.
    private static let boost: Float = 3.5

    /// Makes a sample louder, and gently rounds off the loudest peaks so they don't crackle.
    private static func louder(_ x: Float) -> Float {
        let y = x * boost
        let knee: Float = 0.7
        let size = abs(y)
        guard size > knee else { return y }
        let soft = knee + (1 - knee) * tanh((size - knee) / (1 - knee))
        return y < 0 ? -soft : soft
    }

    private func finishedOne(round myRound: Int) {
        guard myRound == round else { return }
        pending = max(0, pending - 1)
        if pending == 0 { Music.shared.setDucked(Speaker.shared.isSpeaking) }
    }

    private func startAudio(rate: Int) -> Bool {
        if format?.sampleRate != Double(rate) {
            guard let f = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1) else { return false }
            if audio.isRunning { audio.stop() }
            audio.connect(player, to: audio.mainMixerNode, format: f)
            format = f
        }
        if !audio.isRunning {
            do { try audio.start() } catch { return false }
        }
        return true
    }

    private func announce(_ text: String) {
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }

    // MARK: Words

    /// Splits text into sentences, so the first one plays while the next is being made.
    static func sentences(in text: String) -> [String] {
        var result: [String] = []
        var current = ""
        for ch in text {
            current.append(ch)
            if ".!?\n".contains(ch) {
                let line = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if line.rangeOfCharacter(from: .alphanumerics) != nil { result.append(line) }
                current = ""
            }
        }
        let rest = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if rest.rangeOfCharacter(from: .alphanumerics) != nil { result.append(rest) }
        return result
    }

}

/// The voice model itself. It only runs on its own background queue, because making speech is slow.
private final class KokoroEngine: @unchecked Sendable {
    private let queue = DispatchQueue(label: "kokoro", qos: .userInitiated)
    private var tts: SherpaOnnxOfflineTtsWrapper?
    /// Every word the voice knows how to say.
    private var known: Set<String> = []
    /// Lines already made, so lines the game repeats ("Your turn.", "Miss.") play at once.
    private var cache: [String: [Float]] = [:]
    private var cacheOrder: [String] = []
    private var rate = 24_000
    /// Short lines the game says all the time, made ahead while nothing else is happening.
    private static let common = ["Your turn.", "Hit!", "Miss.", "Pick a row to fire at.", "Your turn. Pick a row to fire at."]

    func load(folder: URL) {
        queue.async { [self] in
            guard tts == nil else { return }
            let mainWords = folder.appendingPathComponent("lexicon-en-us.txt").path
            var lexicons = [mainWords]
            if let extra = Bundle.main.path(forResource: "game-words", ofType: "txt") { lexicons.append(extra) }
            known = Self.words(in: lexicons)
            let kokoro = sherpaOnnxOfflineTtsKokoroModelConfig(
                model: folder.appendingPathComponent("model.onnx").path,
                voices: folder.appendingPathComponent("voices.bin").path,
                tokens: folder.appendingPathComponent("tokens.txt").path,
                lexicon: lexicons.joined(separator: ",")
            )
            let model = sherpaOnnxOfflineTtsModelConfig(kokoro: kokoro, numThreads: 2, debug: 0)
            var config = sherpaOnnxOfflineTtsConfig(model: model)
            let made = SherpaOnnxOfflineTtsWrapper(config: &config)
            if made.tts != nil {
                tts = made
                rate = Int(made.sampleRate)
            }
        }
    }

    /// Makes the common lines ahead of time for this voice and speed.
    func prepare(sid: Int, speed: Float) {
        for line in Self.common {
            queue.async(qos: .utility) { [self] in
                // Real lines come first: skip this if one is waiting.
                if waitingLines() == 0 { _ = make(line, sid: sid, speed: speed) }
            }
        }
    }

    private func make(_ text: String, sid: Int, speed: Float) -> [Float] {
        guard let tts else { return [] }
        let key = "\(sid)|\(speed)|\(text)"
        if let hit = cache[key] { return hit }
        let samples = tts.generate(text: spokenForm(text), sid: sid, speed: speed).samples
        cache[key] = samples
        cacheOrder.append(key)
        // About 15 seconds of speech each at most; keep the newest 150 lines.
        if cacheOrder.count > 150 { cache[cacheOrder.removeFirst()] = nil }
        return samples
    }

    func unload() {
        queue.async { [self] in
            tts = nil
            cache = [:]
            cacheOrder = []
        }
    }

    func speak(_ text: String, sid: Int, speed: Float, done: @escaping @Sendable ([Float], Int) -> Void) {
        lock.lock(); waiting += 1; lock.unlock()
        queue.async { [self] in
            let samples = make(text, sid: sid, speed: speed)
            lock.lock(); waiting -= 1; lock.unlock()
            done(samples, rate)
        }
    }

    private let lock = NSLock()
    private var waiting = 0
    private func waitingLines() -> Int {
        lock.lock(); defer { lock.unlock() }
        return waiting
    }

    // MARK: Words

    private static func words(in files: [String]) -> Set<String> {
        var set = Set<String>()
        for path in files {
            guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            text.enumerateLines { line, _ in
                guard !line.hasPrefix("#"), let r = line.range(of: " || ") else { return }
                let word = line[..<r.lowerBound]
                if !word.contains(" ") { set.insert(String(word)) }
            }
        }
        return set
    }

    private lazy var speller: NumberFormatter = {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "en_US")
        f.numberStyle = .spellOut
        return f
    }()

    /// The voice skips words it doesn't know, so "B7" becomes "b seven", "450" becomes
    /// "four hundred fifty", and any other unknown word is spelled out letter by letter.
    func spokenForm(_ text: String) -> String {
        var out = ""
        var token = ""
        func flush() {
            guard !token.isEmpty else { return }
            out += say(token)
            token = ""
        }
        for ch in text.replacingOccurrences(of: "\u{2019}", with: "'") {
            if ch.isLetter || ch.isNumber || (ch == "'" && !token.isEmpty) {
                token.append(ch)
            } else {
                flush()
                out.append(ch)
            }
        }
        flush()
        return out
    }

    private func say(_ raw: String) -> String {
        var token = raw
        while token.hasSuffix("'") { token.removeLast() }
        let lower = token.lowercased()
        if known.isEmpty || known.contains(lower) { return token }
        // Letters then digits: a square like B7, or a number like 450.
        let letters = token.prefix { $0.isLetter }
        let digits = token.dropFirst(letters.count)
        if !digits.isEmpty, digits.allSatisfy(\.isNumber), let n = Int(digits) {
            let number = speller.string(from: NSNumber(value: n))?.replacingOccurrences(of: "-", with: " ") ?? String(n)
            return letters.isEmpty ? number : "\(say(String(letters))) \(number)"
        }
        // Someone's, when the voice only knows the name: say the name.
        if lower.hasSuffix("'s") {
            let base = String(token.dropLast(2))
            return known.contains(base.lowercased()) ? base : spell(base)
        }
        return spell(token)
    }

    private func spell(_ word: String) -> String {
        word.filter(\.isLetter).map { String($0).lowercased() }.joined(separator: " ")
    }
}
