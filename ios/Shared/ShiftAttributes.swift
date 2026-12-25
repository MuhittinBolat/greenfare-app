import ActivityKit
import Foundation

/// Kilit ekranı, Dynamic Island ve CarPlay'deki canlı etkinlik.
struct ShiftAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// good | fair | bad | unsure | idle | stopped
        var verdict: String
        var word: String
        var values: [String]
        var reason: String
        var offers: Int
        var distance: String
    }
    var start: Date
    /// Uygulama uyuduğu için güncellenemeyen eski kartın yerine yazılan söz.
    var idle: String
}
