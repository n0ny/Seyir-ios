import Foundation

/// Kullanıcının bir bölümdeki (Canlı, Filmler, Diziler) kategori düzeni. Kilitten bağımsızdır, şifre istemez.
struct CategoryLayout: Codable, Equatable {
    /// Kategorilerin sırası; boşsa sağlayıcının sırası
    var order: [String] = []
    var hidden: [String] = []

    /// Kullanıcının sırasına dizer; sağlayıcının sonradan eklediği kategoriler sona gelir.
    func arrange(_ items: [String]) -> [String] {
        guard !order.isEmpty else { return items }
        var place: [String: Int] = [:]
        for (i, n) in order.enumerated() where place[n] == nil { place[n] = i }
        return items.enumerated().sorted { a, b in
            let pa = place[a.element] ?? Int.max, pb = place[b.element] ?? Int.max
            return pa == pb ? a.offset < b.offset : pa < pb
        }.map(\.element)
    }
}
