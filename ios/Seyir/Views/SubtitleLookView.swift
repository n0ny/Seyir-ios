import SwiftUI

/// Altyazının boyutu, rengi ve arka planı. Oynatıcıdaki ses/altyazı penceresinden ve Ayarlar'dan açılır.
@MainActor
struct SubtitleLookView: View {
    @Environment(\.theme) private var theme
    @State private var look = SubtitleLook.saved ?? SubtitleLook()
    @State private var custom = SubtitleLook.saved != nil

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            List {
                Section {
                    preview
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section {
                    Picker("", selection: bind(\.size)) {
                        ForEach(SubSize.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(theme.surface)
                } header: { title(loc("Boyut", "Size")) }
                Section {
                    HStack(spacing: 18) {
                        ForEach(SubColor.allCases) { c in
                            Button { set(\.color, c) } label: {
                                ZStack {
                                    Circle().fill(Color(hex: c.rgb))
                                    Circle().stroke(look.color == c ? theme.accent : theme.textDim.opacity(0.4),
                                                    lineWidth: look.color == c ? 3 : 1)
                                    if look.color == c {
                                        Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Color(hex: 0x1A1A1A))
                                    }
                                }
                                .frame(width: 38, height: 38)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(c.label)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(theme.surface)
                } header: { title(loc("Renk", "Color")) }
                Section {
                    Picker("", selection: bind(\.background)) {
                        ForEach(SubBackground.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(theme.surface)
                } header: { title(loc("Arka plan", "Background")) }
                Section {
                    Button(loc("Varsayılana dön", "Reset to default")) {
                        SubtitleLook.save(nil)
                        look = SubtitleLook()
                        custom = false
                    }
                    .disabled(!custom)
                    .listRowBackground(theme.surface)
                } footer: {
                    Text(loc("Görüntünün içine gömülü altyazıda değişmez.", "This doesn't change subtitles burned into the picture."))
                        .foregroundStyle(theme.textDim)
                }
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle(loc("Altyazı görünümü", "Subtitle appearance"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var preview: some View {
        let text = loc("Altyazın böyle görünecek", "Your subtitles will look like this")
        return ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(hex: 0x5B7FA6), Color(hex: 0x2B3F57), Color(hex: 0x141C26)], startPoint: .top, endPoint: .bottom)
            Text(text)
                .font(.system(size: 17 * CGFloat(look.size.scale), weight: .medium))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color(hex: look.color.rgb))
                .shadow(color: .black, radius: 1, x: 1, y: 1)
                .shadow(color: .black, radius: 1, x: -1, y: -1)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.black.opacity(Double(look.background.opacity) / 255))
                .padding(.bottom, 14)
                .padding(.horizontal, 10)
        }
        .frame(height: 130)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func title(_ t: String) -> some View {
        Text(t).font(.footnote.weight(.semibold)).foregroundStyle(theme.textDim)
    }

    private func set<V>(_ path: WritableKeyPath<SubtitleLook, V>, _ v: V) {
        look[keyPath: path] = v
        custom = true
        SubtitleLook.save(look)
    }

    private func bind<V>(_ path: WritableKeyPath<SubtitleLook, V>) -> Binding<V> {
        Binding(get: { look[keyPath: path] }, set: { set(path, $0) })
    }
}
