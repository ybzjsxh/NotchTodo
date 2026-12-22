import AVFoundation

/// Plays completion sounds through a single reusable player so rapid toggles
/// restart the sound instead of stacking overlapping players.
@MainActor
final class CompletionSoundPlayer {
    static let shared = CompletionSoundPlayer()
    private let locator: CompletionSoundLocator
    private var player: AVAudioPlayer?
    private var loadedURL: URL?

    init(locator: CompletionSoundLocator = .live) {
        self.locator = locator
    }

    /// Plays the selected completion sound unless the user turned sound effects off.
    func play(settings: AppSettings = .shared) {
        guard settings.completionSoundEnabled else { return }
        play(settings.completionSound)
    }

    func play(_ sound: CompletionSound) {
        guard let url = locator.url(for: sound) else { return }
        do {
            if loadedURL != url || player == nil {
                player = try AVAudioPlayer(contentsOf: url)
                loadedURL = url
            }
            guard let player else { return }
            player.currentTime = 0
            player.play()
        } catch {
            player = nil
            loadedURL = nil
            // An unreadable custom file falls back to the default built-in sound.
            guard sound != .defaultSound else { return }
            play(.defaultSound)
        }
    }
}