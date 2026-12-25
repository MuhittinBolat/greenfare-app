import AVFoundation

/// Ses oturumu. Çağrılar ekranı dondurabildiği için sırayla, ana iş parçacığının dışında yapılır.
enum Sound {
    private static let queue = DispatchQueue(label: "sound")
    private static var session: AVAudioSession { .sharedInstance() }

    /// Vardiya boyunca: müziği ve navigasyonu etkilemeden yüzen pencereyi açık tutar.
    static func idle() {
        queue.async { try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers]); try? session.setActive(true) }
    }
    /// Konuşurken öteki sesler kısılır.
    static func duck(_ then: @escaping () -> Void) {
        queue.async {
            try? session.setCategory(.playback, mode: .default, options: [.duckOthers]); try? session.setActive(true)
            DispatchQueue.main.async(execute: then)
        }
    }
    /// Kısılan sesler ancak oturum kapanınca eski düzeyine döner.
    static func release(keep: Bool) {
        queue.async { try? session.setActive(false, options: .notifyOthersOnDeactivation) }
        if keep { idle() }
    }
    static func off() { release(keep: false) }
}
