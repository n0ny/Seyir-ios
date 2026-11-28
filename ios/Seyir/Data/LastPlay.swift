import Foundation

/// En son açılan film/bölüm. Açılışta "kaldığın yerden devam" bunu kullanır.
/// Canlı kanal açılınca silinir; o zaman açılışta son kanal açılır.
struct LastPlay: Codable {
    var playlistId: String
    var list: [Channel]
    var index: Int
    var seriesId: String?

    private static let file = "last-play.json"

    static func save(playlistId: String?, list: [Channel], index: Int, seriesId: String?) {
        guard let pid = playlistId, list.indices.contains(index) else { return }
        // Çok uzun bölüm listelerinde dosya şişmesin: bölümün çevresini tut
        var l = list, i = index
        if l.count > 120 {
            let lo = max(0, index - 20), hi = min(l.count, index + 100)
            l = Array(l[lo..<hi]); i = index - lo
        }
        Disk.save(LastPlay(playlistId: pid, list: l, index: i, seriesId: seriesId), to: file)
    }

    static func load() -> LastPlay? { Disk.load(LastPlay.self, from: file) }

    static func clear() { Disk.remove(file) }

    var current: Channel? { list.indices.contains(index) ? list[index] : nil }
}
