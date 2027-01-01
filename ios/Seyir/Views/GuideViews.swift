import SwiftUI

/// "20:00"
func clockText(_ t: Double) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: Lang.current == "en" ? "en_GB" : "tr_TR")
    f.dateFormat = "HH:mm"
    return f.string(from: Date(timeIntervalSince1970: t))
}

func programProgress(_ p: EPGProgram) -> Double {
    let now = Date().timeIntervalSince1970
    guard p.end > p.start else { return 0 }
    return min(max((now - p.start) / (p.end - p.start), 0), 1)
}

/// İnce ilerleme çubuğu
struct ThinProgress: View {
    let value: Double
    let tint: Color
    var track: Color = Color.white.opacity(0.15)
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(tint).frame(width: max(g.size.width * value, value > 0 ? height : 0))
            }
        }
        .frame(height: height)
    }
}

// MARK: - Kanalın günlük yayın akışı

struct EPGScheduleSheet: View {
    let channel: Channel
    var onPlay: (() -> Void)?
    /// Tekrar izle: verilirse geçmiş programlarda "Tekrar izle" çıkar
    var onReplay: ((PlayRequest) -> Void)? = nil

    @EnvironmentObject private var epg: EPGStore
    @EnvironmentObject private var store: AppStore
    @ObservedObject private var reminders = ReminderStore.shared
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var expanded: String?
    @State private var loadingShort = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            let list = epg.schedule(for: channel)
            ZStack {
                theme.background.ignoresSafeArea()
                if list.isEmpty {
                    VStack(spacing: 12) {
                        if loadingShort || epg.loading {
                            ProgressView().controlSize(.large)
                            Text(loc("Yayın akışı yükleniyor…", "Loading the guide…"))
                                .foregroundStyle(theme.textDim)
                        } else {
                            Image(systemName: "calendar.badge.exclamationmark")
                                .font(.system(size: 40, weight: .light))
                                .foregroundStyle(theme.accent)
                            Text(loc("Bu kanal için yayın akışı yok", "No guide for this channel"))
                                .font(.headline)
                                .foregroundStyle(theme.text)
                            Text(loc("Servis sağlayıcın bu kanalın programlarını göndermiyor olabilir.",
                                     "Your provider may not send programs for this channel."))
                                .font(.subheadline)
                                .foregroundStyle(theme.textDim)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(32)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 8, pinnedViews: [.sectionHeaders]) {
                                ForEach(days(list), id: \.0) { day in
                                    Section {
                                        ForEach(day.1) { p in
                                            programRow(p).id(p.id)
                                        }
                                    } header: {
                                        Text(day.0)
                                            .font(.footnote.weight(.bold))
                                            .foregroundStyle(theme.textDim)
                                            .padding(.vertical, 6)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(theme.bgTop.opacity(0.95))
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 24)
                        }
                        .onAppear {
                            if let cur = epg.current(for: channel) ?? epg.next(for: channel) {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                                    proxy.scrollTo(cur.id, anchor: .top)
                                }
                            }
                        }
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if let message {
                    Text(message)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.8), in: Capsule())
                        .padding(.bottom, 24)
                        .padding(.horizontal, 20)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle(channel.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(loc("Kapat", "Close")) { dismiss() }
                }
                if let onPlay {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { onPlay() }
                        } label: {
                            Label(loc("İzle", "Watch"), systemImage: "play.fill")
                        }
                    }
                }
            }
            .themedBars(theme)
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .task {
            if !epg.hasSchedule(channel) {
                loadingShort = true
                await epg.loadShort(for: channel, playlist: store.active)
                loadingShort = false
            }
        }
    }

    private func days(_ list: [EPGProgram]) -> [(String, [EPGProgram])] {
        let cal = Calendar.current
        let f = DateFormatter()
        f.locale = Locale(identifier: Lang.current == "en" ? "en_GB" : "tr_TR")
        f.dateFormat = "d MMMM EEEE"
        var out: [(String, [EPGProgram])] = []
        for p in list {
            let date = Date(timeIntervalSince1970: p.start)
            let title: String
            if cal.isDateInToday(date) { title = loc("Bugün", "Today") }
            else if cal.isDateInTomorrow(date) { title = loc("Yarın", "Tomorrow") }
            else if cal.isDateInYesterday(date) { title = loc("Dün", "Yesterday") }
            else { title = f.string(from: date) }
            if out.last?.0 == title { out[out.count - 1].1.append(p) } else { out.append((title, [p])) }
        }
        return out
    }

    private func programRow(_ p: EPGProgram) -> some View {
        let now = Date().timeIntervalSince1970
        let isNow = p.start <= now && p.end > now
        let isPast = p.end <= now
        let replay = onReplay != nil ? store.catchup(channel, p) : nil
        let reminded = reminders.has(playlistId: store.activeId, channel: channel, program: p)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(clockText(p.start))
                    .font(.subheadline.weight(.bold).monospacedDigit())
                    .foregroundStyle(isNow ? theme.accent : theme.textDim)
                    .frame(width: 50, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if isNow {
                            Text(loc("ŞİMDİ", "NOW"))
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(theme.onAccent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.accentGradient, in: Capsule())
                        }
                        Text(p.title)
                            .font(.subheadline.weight(isNow ? .bold : .semibold))
                            .foregroundStyle(theme.text)
                            .multilineTextAlignment(.leading)
                    }
                    Text("\(clockText(p.start)) – \(clockText(p.end)) · \(formatDuration(p.end - p.start))")
                        .font(.caption)
                        .foregroundStyle(theme.textDim)
                    if isNow {
                        ThinProgress(value: programProgress(p), tint: theme.accent, track: theme.textDim.opacity(0.2))
                            .padding(.top, 2)
                    }
                    if expanded == p.id, let d = p.desc {
                        Text(d)
                            .font(.footnote)
                            .foregroundStyle(theme.text.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 2)
                    }
                    if let req = replay {
                        Button {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onReplay?(req) }
                        } label: {
                            Label(isNow ? loc("Baştan izle", "Watch from start") : loc("Tekrar izle", "Watch replay"),
                                  systemImage: "gobackward")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(theme.onAccent)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(theme.accentGradient, in: Capsule())
                        }
                        .buttonStyle(.borderless)
                        .padding(.top, 4)
                    }
                }
                Spacer(minLength: 0)
                if !isPast && !isNow {
                    Button {
                        Task {
                            let msg = await reminders.toggle(playlistId: store.activeId, channel: channel, program: p)
                            showMessage(msg)
                        }
                    } label: {
                        Image(systemName: reminded ? "bell.fill" : "bell")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(reminded ? Color.orange : theme.textDim)
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(reminded ? loc("Hatırlatıcıyı kaldır", "Remove reminder") : loc("Başlayınca haber ver", "Remind me"))
                }
                if p.desc != nil {
                    Image(systemName: expanded == p.id ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(theme.textDim)
                }
            }
        }
        .padding(12)
        .background(isNow ? theme.accent.opacity(0.12) : theme.surface,
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .opacity(isPast && replay == nil ? 0.55 : 1)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) { expanded = expanded == p.id ? nil : p.id }
        }
    }

    private func showMessage(_ text: String?) {
        guard let text else { return }
        withAnimation { message = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
            withAnimation { if message == text { message = nil } }
        }
    }
}

// MARK: - Rehber (şimdi / sonra)

@MainActor
struct GuideView: View {
    let channels: [Channel]
    let onPlay: (Channel) -> Void
    var onReplay: ((PlayRequest) -> Void)? = nil

    @EnvironmentObject private var epg: EPGStore
    @EnvironmentObject private var store: AppStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var scheduleFor: Channel?

    private var rows: [Channel] {
        let base = channels.filter { epg.hasSchedule($0) }
        let q = query.trimmed.searchKey
        return q.isEmpty ? base : base.filter { $0.sk.contains(q) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                theme.background.ignoresSafeArea()
                if epg.loading && !epg.hasData {
                    VStack(spacing: 12) {
                        ProgressView().controlSize(.large)
                        Text(loc("Yayın akışı indiriliyor…", "Downloading the guide…"))
                            .foregroundStyle(theme.textDim)
                    }
                } else if rows.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "calendar")
                            .font(.system(size: 40, weight: .light))
                            .foregroundStyle(theme.accent)
                        Text(query.isEmpty ? loc("Yayın akışı bulunamadı", "No guide found") : loc("Sonuç bulunamadı", "No results"))
                            .font(.headline)
                            .foregroundStyle(theme.text)
                        if query.isEmpty {
                            Text(epg.errorText ?? loc("Bu listedeki kanallar için yayın akışı yok ya da henüz indirilmedi. Ayarlar > Yayın akışı'ndan güncelleyebilirsin.",
                                                      "There is no guide for these channels yet. You can update it in Settings > TV guide."))
                                .font(.subheadline)
                                .foregroundStyle(theme.textDim)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding(32)
                } else {
                    List {
                        ForEach(rows) { ch in
                            guideRow(ch)
                                .listRowBackground(Color.clear)
                                .listRowSeparatorTint(theme.textDim.opacity(0.15))
                                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle(loc("Rehber", "Guide"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: loc("Kanal ara", "Search channels"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(loc("Kapat", "Close")) { dismiss() }
                }
            }
            .themedBars(theme)
        }
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .sheet(item: $scheduleFor) { ch in
            EPGScheduleSheet(channel: ch, onPlay: {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onPlay(ch) }
            }, onReplay: onReplay.map { cb -> (PlayRequest) -> Void in
                { req in
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { cb(req) }
                }
            })
            .environmentObject(epg)
            .environmentObject(store)
            .environment(\.theme, theme)
        }
    }

    private func guideRow(_ ch: Channel) -> some View {
        let cur = epg.current(for: ch)
        let nxt = epg.next(for: ch)
        return HStack(alignment: .top, spacing: 10) {
            Button {
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onPlay(ch) }
            } label: {
                VStack(spacing: 4) {
                    ChannelLogo(channel: ch, size: 44)
                    Text(ch.name)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.text)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .frame(width: 70)
                }
            }
            .buttonStyle(.borderless)

            Button {
                scheduleFor = ch
            } label: {
                VStack(alignment: .leading, spacing: 8) {
                    if let cur {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(loc("ŞİMDİ", "NOW"))
                                    .font(.caption2.weight(.heavy))
                                    .foregroundStyle(theme.accent)
                                Text("\(clockText(cur.start)) – \(clockText(cur.end))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(theme.textDim)
                            }
                            Text(cur.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(theme.text)
                                .lineLimit(2)
                            ThinProgress(value: programProgress(cur), tint: theme.accent, track: theme.textDim.opacity(0.2))
                        }
                    }
                    if let nxt {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(loc("SONRA", "NEXT"))
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(theme.textDim)
                            Text(clockText(nxt.start))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(theme.textDim)
                            Text(nxt.title)
                                .font(.caption)
                                .foregroundStyle(theme.text.opacity(0.8))
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
        }
    }
}
