import SwiftUI

/// Kategoriye basılı tutunca açılan menü
@ViewBuilder
func categoryMenuItems(locked: Bool, edit: @escaping () -> Void, front: @escaping () -> Void,
                       hide: @escaping () -> Void, lock: @escaping () -> Void) -> some View {
    Button(action: edit) {
        Label(loc("Sırasını değiştir", "Change its position"), systemImage: "line.3.horizontal")
    }
    Button(action: front) {
        Label(loc("En başa al", "Move to the front"), systemImage: "arrow.left.to.line")
    }
    Button(action: hide) {
        Label(loc("Gizle", "Hide"), systemImage: "eye.slash")
    }
    Button(action: lock) {
        if locked {
            Label(loc("Kilidi kaldır", "Remove lock"), systemImage: "lock.open")
        } else {
            Label(loc("Kilitle", "Lock"), systemImage: "lock")
        }
    }
}

var hiddenCategoriesNote: String {
    loc("Bazı kategoriler gizli. Ayarlar > \"Kategorileri düzenle\" ile geri getirebilirsin.",
        "Some categories are hidden. You can bring them back in Settings > \"Edit categories\".")
}

/// Kategori gizlenince altta birkaç saniye görünen bant
@MainActor
struct HiddenCategoryBar: View {
    let kind: LibraryKind
    @EnvironmentObject private var store: AppStore
    @Environment(\.theme) private var theme

    var body: some View {
        VStack {
            Spacer()
            if let h = store.justHidden, h.kind == kind {
                HStack(spacing: 12) {
                    Image(systemName: "eye.slash").foregroundStyle(theme.textDim)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(loc("\"\(Channel.groupTitle(h.name))\" gizlendi", "\"\(Channel.groupTitle(h.name))\" is hidden"))
                            .font(.subheadline.weight(.semibold)).foregroundStyle(theme.text).lineLimit(1)
                        Text(loc("Ayarlar > Kategorileri düzenle", "Settings > Edit categories"))
                            .font(.caption).foregroundStyle(theme.textDim)
                    }
                    Spacer(minLength: 8)
                    Button(loc("Geri al", "Undo")) { withAnimation { store.showGroup(kind, h.name) } }
                        .font(.subheadline.weight(.bold))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(theme.surface2, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
                .frame(maxWidth: 520)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task(id: h) {
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                    if !Task.isCancelled { withAnimation { store.clearJustHidden(h) } }
                }
            }
        }
    }
}

struct CategoryEditRequest: Identifiable {
    let id = UUID()
    let kind: LibraryKind
    /// Sayfa bu kategorinin üstünde açılır
    var at: String?
}

@MainActor
struct CategoryEditorSheet: View {
    let request: CategoryEditRequest
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    var body: some View {
        NavigationStack {
            CategoryEditorView(kind: request.kind, at: request.at)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(loc("Bitti", "Done")) { dismiss() }
                    }
                }
                .themedBars(theme)
        }
        .tint(theme.accent)
        .preferredColorScheme(theme.isDark ? .dark : .light)
    }
}

/// Kategorilerin sırası ve gizlenmesi. Değişiklik anında kaydedilir.
@MainActor
struct CategoryEditorView: View {
    @State var kind: LibraryKind = .live
    var at: String?
    @EnvironmentObject private var store: AppStore
    @Environment(\.theme) private var theme

    var body: some View {
        let names = store.arrangedGroups(kind)
        let hidden = store.hiddenGroups(kind)
        ZStack {
            theme.background.ignoresSafeArea()
            ScrollViewReader { proxy in
                List {
                    Section {
                        Picker("", selection: $kind) {
                            Text(loc("Canlı", "Live")).tag(LibraryKind.live)
                            Text(loc("Filmler", "Movies")).tag(LibraryKind.vod)
                            Text(loc("Diziler", "Series")).tag(LibraryKind.ser)
                        }
                        .pickerStyle(.segmented)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                    if names.isEmpty {
                        Text(loc("Bu bölümde henüz kategori yok.", "There are no categories in this section yet."))
                            .foregroundStyle(theme.textDim)
                            .listRowBackground(theme.surface)
                    } else {
                        Section {
                            ForEach(names, id: \.self) { g in
                                row(g, off: hidden.contains(g))
                                    .listRowBackground(g == at ? theme.surface2 : theme.surface)
                            }
                            .onMove { from, to in move(names, from, to) }
                        } header: {
                            Text(loc("Çizgilerden tutup sürükle. Göze basınca gizlenir.", "Drag by the handle. Tap the eye to hide."))
                                .font(.footnote)
                                .foregroundStyle(theme.textDim)
                                .textCase(nil)
                        }
                        Section {
                            Button(hidden.isEmpty ? loc("Hepsini gizle", "Hide all") : loc("Hepsini göster", "Show all")) {
                                var l = store.layout(kind)
                                l.hidden = hidden.isEmpty ? names : []
                                store.setLayout(kind, l)
                            }
                            .listRowBackground(theme.surface)
                            Button(loc("Varsayılan sıraya dön", "Back to the default order")) {
                                var l = store.layout(kind)
                                l.order = []
                                store.setLayout(kind, l)
                            }
                            .disabled(store.layout(kind).order.isEmpty)
                            .listRowBackground(theme.surface)
                        }
                    }
                }
                .environment(\.editMode, .constant(.active))
                .scrollContentBackground(.hidden)
                .onAppear {
                    guard let at else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        withAnimation { proxy.scrollTo(at, anchor: .center) }
                    }
                }
            }
        }
        .navigationTitle(loc("Kategoriler", "Categories"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ g: String, off: Bool) -> some View {
        HStack(spacing: 12) {
            Button {
                if off { store.showGroup(kind, g) } else { hide(g) }
            } label: {
                Image(systemName: off ? "eye.slash" : "eye")
                    .foregroundStyle(off ? theme.textDim : theme.accent)
                    .frame(width: 36, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(off ? loc("Göster", "Show") : loc("Gizle", "Hide"))
            if store.isGroupLocked(kind, g) {
                Image(systemName: "lock.fill").font(.caption).foregroundStyle(Color.orange)
            }
            Text(Channel.groupTitle(g))
                .foregroundStyle(theme.text)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(formatCount(store.groupCount(kind, g)))
                .font(.caption.monospacedDigit())
                .foregroundStyle(theme.textDim)
        }
        .opacity(off ? 0.5 : 1)
    }

    /// Bu sayfada zaten göz düğmesi var; "Geri al" bandı gerekmez
    private func hide(_ g: String) {
        var l = store.layout(kind)
        l.hidden.append(g)
        store.setLayout(kind, l)
    }

    private func move(_ names: [String], _ from: IndexSet, _ to: Int) {
        var n = names
        n.move(fromOffsets: from, toOffset: to)
        var l = store.layout(kind)
        l.order = n
        store.setLayout(kind, l)
    }
}
