import Foundation

/// Ana sayfada gösterilecek film ve diziler (liste her yüklendiğinde arka planda hazırlanır)
struct HomeFeed {
    static let keep = 60
    var newMovies: [VodItem] = []
    /// Ekleme tarihi olmayan listelerde (M3U) her gruptan birer film
    var picks: [VodItem] = []
    var newSeries: [SeriesItem] = []

    static func make(_ movies: [VodItem], _ series: [SeriesItem]) -> HomeFeed {
        var f = HomeFeed()
        f.newMovies = newest(movies) { $0.added }
        f.picks = f.newMovies.isEmpty ? pick(movies) : []
        f.newSeries = newest(series) { $0.added }
        return f
    }

    private static func newest<T>(_ l: [T], _ at: (T) -> Double?) -> [T] {
        let dated: [(Int, Double)] = l.indices.compactMap { i in
            guard let a = at(l[i]), a > 0 else { return nil }
            return (i, a)
        }
        return dated.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }.prefix(keep).map { l[$0.0] }
    }

    /// Tek grup satırı doldurmasın
    private static func pick(_ l: [VodItem]) -> [VodItem] {
        var order: [String] = []
        var groups: [String: [VodItem]] = [:]
        for v in l {
            if groups[v.group] == nil { order.append(v.group) }
            if groups[v.group, default: []].count < 8 { groups[v.group, default: []].append(v) }
        }
        var out: [VodItem] = []
        for i in 0..<8 {
            for g in order {
                if let a = groups[g], i < a.count { out.append(a[i]) }
                if out.count >= keep { return out }
            }
        }
        return out
    }
}

/// Dizide son izlenen bölümün adı ve görseli (ana sayfadaki kart için)
struct EpisodeMark: Codable, Equatable {
    var season: Int
    var number: Int
    var image: String?

    init?(_ ch: Channel) {
        // Oynatıcıya giden bölümün alt yazısı "S01E05 · Bölüm adı" biçimindedir
        guard let r = ch.group.range(of: "^S[0-9]+E[0-9]+", options: .regularExpression) else { return nil }
        let p = ch.group[r].dropFirst().split(separator: "E")
        guard p.count == 2, let s = Int(p[0]), let n = Int(p[1]) else { return nil }
        season = s
        number = n
        image = ch.logo
    }

    var label: String { loc("\(season). sezon \(number). bölüm", "Season \(season), episode \(number)") }
}

/// Yarım kalan film ya da dizi bölümü
struct ResumeItem: Identifiable {
    enum Target {
        case movie(VodItem)
        case series(SeriesItem)

        var id: String {
            switch self {
            case .movie(let m): return "m:" + m.key
            case .series(let s): return "s:" + s.id
            }
        }
    }

    let target: Target
    let progress: WatchProgress
    var mark: EpisodeMark?
    var backdrop: String?

    var id: String { target.id }

    var title: String {
        switch target {
        case .movie(let m): return m.name
        case .series(let s): return s.name
        }
    }

    var poster: URL? {
        switch target {
        case .movie(let m): return m.posterURL
        case .series(let s): return s.posterURL
        }
    }

    /// Filmin/dizinin geniş görseli, yoksa bölümün kendi (yatay) görseli
    var wide: URL? {
        if let b = backdrop, let u = URL(string: b) { return u }
        guard case .series(let s) = target, let i = mark?.image, !i.isEmpty, i != s.poster else { return nil }
        return URL(string: i)
    }

    var subtitle: String {
        let left = max(Int((progress.duration - progress.position) / 60), 1)
        return [mark?.label, loc("\(left) dk kaldı", "\(left) min left")].compactMap { $0 }.joined(separator: "  ·  ")
    }
}
