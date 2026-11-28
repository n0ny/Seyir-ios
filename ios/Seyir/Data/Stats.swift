import SwiftUI

/// İzleme istatistikleri (yalnız cihazda). Oynatıcı oynarken 10 saniyede bir kaydedilir.
struct MonthStats: Codable {
    var live: Double = 0
    var vod: Double = 0
    var ser: Double = 0
    var titles: [String: Double] = [:]
    var hours: [Double] = Array(repeating: 0, count: 24)
    var weekdays: [Double] = Array(repeating: 0, count: 7)

    var total: Double { live + vod + ser }
}

enum WatchKind { case live, vod, ser }

@MainActor
final class StatsStore: ObservableObject {
    static let shared = StatsStore()

    @Published private(set) var months: [String: MonthStats] = [:]
    private let key = "watch_stats"
    private var unsaved = 0

    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let m = try? JSONDecoder().decode([String: MonthStats].self, from: d) {
            months = m
        }
    }

    static func monthKey(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    func add(_ kind: WatchKind, title: String, seconds: Double) {
        let now = Date()
        let k = StatsStore.monthKey(now)
        var m = months[k] ?? MonthStats()
        switch kind {
        case .live: m.live += seconds
        case .vod: m.vod += seconds
        case .ser: m.ser += seconds
        }
        m.titles[title, default: 0] += seconds
        let cal = Calendar.current
        let h = cal.component(.hour, from: now)
        let wd = (cal.component(.weekday, from: now) + 5) % 7 // Pazartesi = 0
        if m.hours.count == 24 { m.hours[h] += seconds }
        if m.weekdays.count == 7 { m.weekdays[wd] += seconds }
        // Çok fazla başlık birikmesin: en çok izlenen 200'ü tut
        if m.titles.count > 400 {
            m.titles = Dictionary(uniqueKeysWithValues: m.titles.sorted { $0.value > $1.value }.prefix(200).map { ($0.key, $0.value) })
        }
        months[k] = m
        Telemetry.shared.addWatch(kind, seconds: Int(seconds))
        unsaved += 1
        if unsaved >= 3 { save() }
    }

    func save() {
        unsaved = 0
        if let d = try? JSONEncoder().encode(months) {
            UserDefaults.standard.set(d, forKey: key)
        }
    }

    func reset() {
        months = [:]
        save()
    }
}

/// "3 sa 12 dk"
func durationText(_ seconds: Double) -> String {
    let m = Int(seconds / 60)
    return loc("\(m / 60) sa \(m % 60) dk", "\(m / 60)h \(m % 60)m")
}

// MARK: - Ekran

@MainActor
struct StatsView: View {
    @ObservedObject private var stats = StatsStore.shared
    @Environment(\.theme) private var theme
    @State private var lastMonth = false
    @State private var confirmReset = false

    private var month: MonthStats {
        let date = lastMonth ? (Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()) : Date()
        return stats.months[StatsStore.monthKey(date)] ?? MonthStats()
    }

    private let liveColor = Color(hex: 0x4FC3F7)
    private let vodColor = Color(hex: 0xFFB74D)
    private let serColor = Color(hex: 0x81C784)

    var body: some View {
        let m = month
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Picker("", selection: $lastMonth) {
                    Text(loc("Bu ay", "This month")).tag(false)
                    Text(loc("Geçen ay", "Last month")).tag(true)
                }
                .pickerStyle(.segmented)

                Text(durationText(m.total))
                    .font(.system(size: 46, weight: .heavy, design: .rounded))
                    .foregroundStyle(theme.text)

                // Tür dağılımı
                GeometryReader { g in
                    HStack(spacing: 2) {
                        if m.total > 0 {
                            liveColor.frame(width: g.size.width * m.live / m.total)
                            vodColor.frame(width: g.size.width * m.vod / m.total)
                            serColor.frame(width: g.size.width * m.ser / m.total)
                        } else {
                            theme.surface2
                        }
                    }
                    .clipShape(Capsule())
                }
                .frame(height: 10)

                VStack(alignment: .leading, spacing: 8) {
                    legend(liveColor, loc("Canlı TV", "Live TV"), m.live)
                    legend(vodColor, loc("Filmler", "Movies"), m.vod)
                    legend(serColor, loc("Diziler", "Series"), m.ser)
                }

                let top = m.titles.sorted { $0.value > $1.value }.prefix(5)
                if !top.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(loc("En çok izlenenler", "Most watched"))
                            .font(.headline)
                            .foregroundStyle(theme.text)
                        let maxV = top.first?.value ?? 1
                        ForEach(Array(top), id: \.key) { item in
                            HStack(spacing: 12) {
                                Text(item.key)
                                    .font(.subheadline)
                                    .foregroundStyle(theme.text)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                ThinProgress(value: item.value / maxV, tint: theme.accent, track: theme.textDim.opacity(0.2), height: 8)
                                    .frame(width: 110)
                                Text(durationText(item.value))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(theme.textDim)
                                    .frame(width: 70, alignment: .trailing)
                            }
                        }
                    }
                }

                if m.total > 0 {
                    VStack(alignment: .leading, spacing: 10) {
                        if let h = m.hours.indices.max(by: { m.hours[$0] < m.hours[$1] }) {
                            Label(loc("En çok \(String(format: "%02d", h)):00 civarı izliyorsun", "You watch most around \(String(format: "%02d", h)):00"),
                                  systemImage: "clock")
                        }
                        if let d = m.weekdays.indices.max(by: { m.weekdays[$0] < m.weekdays[$1] }) {
                            Label(loc("En yoğun gün: \(dayName(d))", "Busiest day: \(dayName(d))"), systemImage: "calendar")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(theme.text)

                    ShareLink(item: shareText(m)) {
                        Label(loc("Paylaş", "Share"), systemImage: "square.and.arrow.up")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .overlay(Capsule().stroke(theme.accent, lineWidth: 1.5))
                    }
                    .tint(theme.accent)
                } else {
                    Text(loc("Bu dönemde henüz izleme yok.", "No watching in this period yet."))
                        .font(.subheadline)
                        .foregroundStyle(theme.textDim)
                }

                Text(loc("İstatistikler yalnız bu cihazda tutulur, hiçbir yere gönderilmez.",
                         "Statistics are kept only on this device and never sent anywhere."))
                    .font(.caption)
                    .foregroundStyle(theme.textDim)

                Button(role: .destructive) {
                    confirmReset = true
                } label: {
                    Text(loc("İstatistikleri sıfırla", "Reset statistics"))
                        .font(.subheadline)
                }
            }
            .padding(20)
            .frame(maxWidth: 700)
            .frame(maxWidth: .infinity)
        }
        .background(theme.background.ignoresSafeArea())
        .navigationTitle(loc("İzleme istatistikleri", "Watching statistics"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(loc("İstatistikler sıfırlansın mı?", "Reset statistics?"), isPresented: $confirmReset, titleVisibility: .visible) {
            Button(loc("Sıfırla", "Reset"), role: .destructive) { stats.reset() }
            Button(loc("Vazgeç", "Cancel"), role: .cancel) {}
        }
    }

    private func legend(_ c: Color, _ title: String, _ v: Double) -> some View {
        HStack(spacing: 8) {
            Circle().fill(c).frame(width: 10, height: 10)
            Text(title).foregroundStyle(theme.text)
            Text("· " + durationText(v)).foregroundStyle(theme.textDim)
        }
        .font(.subheadline)
    }

    private func dayName(_ i: Int) -> String {
        let tr = ["Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar"]
        let en = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
        return Lang.current == "en" ? en[i] : tr[i]
    }

    private func shareText(_ m: MonthStats) -> String {
        let top = m.titles.sorted { $0.value > $1.value }.prefix(3).map { $0.key }.joined(separator: ", ")
        return loc("Seyir IPTV ile \(lastMonth ? "geçen ay" : "bu ay") \(durationText(m.total)) izledim. En çok: \(top) 📺",
                   "I watched \(durationText(m.total)) \(lastMonth ? "last month" : "this month") with Seyir IPTV. Most: \(top) 📺")
    }
}
