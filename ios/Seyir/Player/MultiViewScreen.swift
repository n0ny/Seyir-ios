import SwiftUI
#if VLC4
import VLCKit
#else
import MobileVLCKit
#endif

/// Çoklu ekran: 2–4 kanal aynı anda. Sesi yalnız seçili (çerçeveli) kutu verir; kutuya dokununca ses ona geçer.
final class MultiEngine: ObservableObject {
    let players: [VLCMediaPlayer] = (0..<4).map { _ in VLCMediaPlayer() }
    @Published private(set) var active = 0

    func play(_ slot: Int, url: String) {
        guard players.indices.contains(slot), let u = URL(string: url) else { return }
        let p = players[slot]
        p.stop()
        let made: VLCMedia? = VLCMedia(url: u)
        guard let m = made else { return }
        let buffer = (UserDefaults.standard.object(forKey: "buffer_ms") as? Int) ?? 1500
        m.addOption(":network-caching=\(buffer)")
        m.addOption(":live-caching=\(buffer)")
        p.media = m
        p.play()
        applyVolumes()
        // Ses ayarı oynatma başladıktan sonra da uygulansın
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.applyVolumes() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.applyVolumes() }
    }

    func stop(_ slot: Int) {
        guard players.indices.contains(slot) else { return }
        players[slot].stop()
    }

    func setActive(_ slot: Int) {
        active = slot
        applyVolumes()
    }

    func applyVolumes() {
        for (i, p) in players.enumerated() {
            if let a = p.audio as VLCAudio? {
                a.volume = numericCast(i == active ? 100 : 0)
            }
        }
    }

    func stopAll() {
        for p in players { p.stop() }
    }
}

@MainActor
struct MultiViewScreen: View {
    enum Layout: String, CaseIterable, Identifiable {
        case two, four, onePlusTwo
        var id: String { rawValue }
        var slots: Int {
            switch self {
            case .two: return 2
            case .four: return 4
            case .onePlusTwo: return 3
            }
        }
        var icon: String {
            switch self {
            case .two: return "rectangle.split.2x1"
            case .four: return "rectangle.split.2x2"
            case .onePlusTwo: return "rectangle.split.1x2"
            }
        }
        var label: String {
            switch self {
            case .two: return loc("2 ekran", "2 screens")
            case .four: return loc("4 ekran", "4 screens")
            case .onePlusTwo: return loc("1 büyük + 2 küçük", "1 large + 2 small")
            }
        }
    }

    let channels: [Channel]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @StateObject private var engine = MultiEngine()
    @State private var layout: Layout = UIDevice.current.userInterfaceIdiom == .pad ? .four : .two
    @State private var slots: [Channel?] = [nil, nil, nil, nil]
    @State private var pickFor: Int?
    @State private var showBar = true
    @State private var hideWork: DispatchWorkItem?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Color.black.ignoresSafeArea()
                grid(geo.size)
                if showBar {
                    topBar
                        .transition(.opacity)
                }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            Task { @MainActor in AnnouncementCenter.shared.playerOpen += 1 }
            UIApplication.shared.isIdleTimerDisabled = true
            scheduleHide()
        }
        .onDisappear {
            Task { @MainActor in AnnouncementCenter.shared.playerOpen = max(0, AnnouncementCenter.shared.playerOpen - 1) }
            UIApplication.shared.isIdleTimerDisabled = false
            engine.stopAll()
        }
        .sheet(item: Binding(get: { pickFor.map { PickSlot(id: $0) } }, set: { pickFor = $0?.id })) { slot in
            NavigationStack {
                ChannelPickerList(list: channels, current: -1, theme: theme, onPick: { i in
                    assign(slot.id, channels[i])
                    pickFor = nil
                })
                .background(theme.background.ignoresSafeArea())
                .navigationTitle(loc("Kanal seç", "Choose a channel"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(loc("Vazgeç", "Cancel")) { pickFor = nil }
                    }
                }
            }
            .preferredColorScheme(theme.isDark ? .dark : .light)
        }
    }

    private struct PickSlot: Identifiable { let id: Int }

    // MARK: - Düzen

    @ViewBuilder
    private func grid(_ size: CGSize) -> some View {
        let landscape = size.width > size.height
        let gap: CGFloat = 2
        switch layout {
        case .two:
            if landscape {
                HStack(spacing: gap) { tile(0); tile(1) }
            } else {
                VStack(spacing: gap) { tile(0); tile(1) }
            }
        case .four:
            VStack(spacing: gap) {
                HStack(spacing: gap) { tile(0); tile(1) }
                HStack(spacing: gap) { tile(2); tile(3) }
            }
        case .onePlusTwo:
            if landscape {
                HStack(spacing: gap) {
                    tile(0).frame(width: size.width * 0.66)
                    VStack(spacing: gap) { tile(1); tile(2) }
                }
            } else {
                VStack(spacing: gap) {
                    tile(0).frame(height: size.height * 0.5)
                    HStack(spacing: gap) { tile(1); tile(2) }
                }
            }
        }
    }

    private func tile(_ i: Int) -> some View {
        let ch = slots[i]
        let isActive = engine.active == i && ch != nil
        return ZStack(alignment: .bottomLeading) {
            Color(white: 0.06)
            VLCVideoSurface(player: engine.players[i])
                .opacity(ch == nil ? 0 : 1)
            if ch == nil {
                Button {
                    pickFor = i
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(theme.accentGradient)
                        Text(loc("Kanal ekle", "Add channel"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .buttonStyle(.plain)
            } else if let ch {
                HStack(spacing: 6) {
                    if isActive {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(theme.accent)
                    }
                    Text(ch.name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.black.opacity(0.55), in: Capsule())
                .padding(8)
                .opacity(showBar || isActive ? 1 : 0)
            }
        }
        .overlay(
            Rectangle().stroke(isActive ? theme.accent : Color.clear, lineWidth: 3)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if ch != nil {
                engine.setActive(i)
            }
            flashBar()
        }
        .contextMenu {
            if ch != nil {
                Button { pickFor = i } label: { Label(loc("Kanalı değiştir", "Change channel"), systemImage: "arrow.triangle.2.circlepath") }
                Button(role: .destructive) {
                    engine.stop(i)
                    slots[i] = nil
                } label: { Label(loc("Kaldır", "Remove"), systemImage: "xmark") }
            }
        }
        .clipped()
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Color.black.opacity(0.55), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(loc("Kapat", "Close"))

            Text(loc("Çoklu ekran", "Multi-view"))
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.black.opacity(0.55), in: Capsule())

            Spacer()

            ForEach(Layout.allCases) { l in
                Button {
                    setLayout(l)
                } label: {
                    Image(systemName: l.icon)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(layout == l ? theme.onAccent : Color.white)
                        .frame(width: 40, height: 40)
                        .background(layout == l ? AnyShapeStyle(theme.accentGradient) : AnyShapeStyle(Color.black.opacity(0.55)),
                                    in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l.label)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
    }

    // MARK: - İşlemler

    private func assign(_ slot: Int, _ ch: Channel) {
        slots[slot] = ch
        engine.play(slot, url: ch.url)
        if slots.compactMap({ $0 }).count == 1 { engine.setActive(slot) }
        flashBar()
    }

    private func setLayout(_ l: Layout) {
        layout = l
        for i in l.slots..<4 where slots[i] != nil {
            engine.stop(i)
            slots[i] = nil
        }
        if engine.active >= l.slots { engine.setActive(0) }
        flashBar()
    }

    private func flashBar() {
        withAnimation(.easeInOut(duration: 0.2)) { showBar = true }
        scheduleHide()
    }

    private func scheduleHide() {
        hideWork?.cancel()
        let w = DispatchWorkItem { withAnimation(.easeInOut(duration: 0.3)) { showBar = false } }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: w)
    }
}
