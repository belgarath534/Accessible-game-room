import AVFoundation
import UIKit

/// Says game events out loud: through VoiceOver when it's running (so it uses the
/// player's own VoiceOver voice and speed), otherwise with the iPhone's voice.
@MainActor
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()

    private let synth = AVSpeechSynthesizer()
    private var pendingAnnouncements = 0
    private var lastAnnouncement = Date.distantPast
    private(set) var lastSpoken = ""

    override init() {
        super.init()
        synth.delegate = self
        NotificationCenter.default.addObserver(forName: UIAccessibility.announcementDidFinishNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pendingAnnouncements = max(0, self.pendingAnnouncements - 1)
                Music.shared.setDucked(self.isSpeaking)
            }
        }
    }

    /// Kokoro speaks when it's chosen and downloaded.
    private var useKokoro: Bool {
        GameSettings.shared.voice == .kokoro && KokoroVoice.shared.isReady
    }

    /// Until Kokoro is downloaded, choosing it works like the automatic setting.
    private var useVoiceOver: Bool {
        let voice = GameSettings.shared.voice
        let automatic = voice == .automatic || (voice == .kokoro && !KokoroVoice.shared.isReady)
        return automatic && UIAccessibility.isVoiceOverRunning
    }

    /// True while something is still being read.
    var isSpeaking: Bool {
        if synth.isSpeaking || KokoroVoice.shared.isSpeaking { return true }
        // VoiceOver doesn't always report the end of an announcement, so give up after a while.
        return pendingAnnouncements > 0 && Date().timeIntervalSince(lastAnnouncement) < 6
    }

    /// Speak a line. `interrupt` cuts off whatever is being said (used for the player's own taps).
    func say(_ text: String, interrupt: Bool = false) {
        guard !text.isEmpty, GameSettings.shared.voice != .off else { return }
        lastSpoken = text
        if useKokoro {
            KokoroVoice.shared.say(text, interrupt: interrupt)
        } else if useVoiceOver {
            // Queued lines wait their turn; the player's own taps cut in.
            let message = NSAttributedString(string: text,
                                             attributes: [.accessibilitySpeechQueueAnnouncement: NSNumber(value: !interrupt)])
            pendingAnnouncements += 1
            lastAnnouncement = Date()
            UIAccessibility.post(notification: .announcement, argument: message)
        } else {
            if interrupt, synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
            let u = AVSpeechUtterance(string: text)
            u.rate = Float(AVSpeechUtteranceMinimumSpeechRate
                           + (AVSpeechUtteranceMaximumSpeechRate - AVSpeechUtteranceMinimumSpeechRate) * Float(GameSettings.shared.speechRate))
            u.volume = Float(GameSettings.shared.voiceVolume)
            synth.speak(u)
        }
        Music.shared.setDucked(true)
    }

    func stop() {
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
        KokoroVoice.shared.stop()
        pendingAnnouncements = 0
        Music.shared.setDucked(false)
    }

    /// Waits until nothing is being read (or a few seconds pass), so bots don't talk over each other.
    func waitUntilQuiet(timeout: Double = 8) async {
        let end = Date().addingTimeInterval(timeout)
        while isSpeaking && Date() < end {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in Music.shared.setDucked(self.isSpeaking) }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        Task { @MainActor in Music.shared.setDucked(self.isSpeaking) }
    }
}
