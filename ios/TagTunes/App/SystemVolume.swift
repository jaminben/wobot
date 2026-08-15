import Foundation
import MediaPlayer
import AVFoundation

/// Nudges the system output volume.
///
/// There is no public API to set output volume — `AVAudioSession.outputVolume`
/// is read-only. The only route is driving `MPVolumeView`'s embedded slider,
/// which is undocumented-adjacent but has worked for a decade and is what every
/// app with a volume command does.
///
/// Two consequences worth knowing:
/// - It's a no-op on some routes (notably CarPlay and some Bluetooth devices)
///   that own their own volume. The command silently does nothing there rather
///   than failing loudly, which is the right call for a child holding the
///   phone.
/// - If Apple ever removes the slider, this degrades to a no-op rather than
///   crashing, because the lookup is a `compactMap` and not a force-cast.
@MainActor
enum SystemVolume {
    private static let volumeView = MPVolumeView(frame: .zero)

    private static var slider: UISlider? {
        volumeView.subviews.compactMap { $0 as? UISlider }.first
    }

    static var current: Float {
        AVAudioSession.sharedInstance().outputVolume
    }

    static func nudge(by delta: Float) {
        set(current + delta)
    }

    static func set(_ value: Float) {
        guard let slider else { return }
        let clamped = min(max(value, 0), 1)
        // A tiny delay avoids the change being swallowed when the view isn't
        // in a window yet on first use.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
            slider.value = clamped
            slider.sendActions(for: .valueChanged)
        }
    }
}
