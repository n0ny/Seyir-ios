import SwiftUI

/// Şifre isteği: doğru şifreden (ya da yeni şifre belirlendikten) sonra action çalışır.
struct PinRequest: Identifiable {
    let id = UUID()
    let title: String
    let action: () -> Void
}

/// 4 haneli şifre penceresi. Şifre yoksa önce yeni şifre belirletir (iki kez yazdırarak).
struct PinPadView: View {
    @EnvironmentObject private var lock: LockManager
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    let request: PinRequest
    /// true: mevcut şifre olsa bile yeni şifre belirlet (şifre değiştirme)
    var forceNew = false

    private enum Step { case verify, newFirst, newSecond }

    @State private var step: Step = .verify
    @State private var entered = ""
    @State private var firstNew = ""
    @State private var message: String?
    @State private var shake = false

    var body: some View {
        VStack(spacing: 22) {
            Capsule()
                .fill(theme.textDim.opacity(0.4))
                .frame(width: 40, height: 5)
                .padding(.top, 10)

            Image(systemName: "lock.fill")
                .font(.system(size: 30))
                .foregroundStyle(theme.accent)

            Text(stepTitle)
                .font(.title3.weight(.bold))
                .foregroundStyle(theme.text)
                .multilineTextAlignment(.center)

            Text(message ?? subtitle)
                .font(.footnote)
                .foregroundStyle(message == nil ? theme.textDim : Color.red.opacity(0.9))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .frame(minHeight: 36)

            HStack(spacing: 18) {
                ForEach(0..<4, id: \.self) { i in
                    Circle()
                        .fill(i < entered.count ? theme.accent : Color.clear)
                        .overlay(Circle().stroke(theme.textDim.opacity(0.6), lineWidth: 1.5))
                        .frame(width: 16, height: 16)
                }
            }
            .offset(x: shake ? -10 : 0)
            .animation(.default.repeatCount(3, autoreverses: true).speed(4), value: shake)

            keypad

            Spacer(minLength: 0)
        }
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.background.ignoresSafeArea())
        .onAppear {
            step = (forceNew || !lock.hasPin) ? .newFirst : .verify
        }
    }

    private var stepTitle: String {
        switch step {
        case .verify: return request.title
        case .newFirst: return loc("Yeni şifre belirle", "Set a new PIN")
        case .newSecond: return loc("Şifreyi tekrar yaz", "Enter the PIN again")
        }
    }

    private var subtitle: String {
        switch step {
        case .verify: return lock.ask.rule + " " + loc("Ayarlar > Kilit'ten değiştirebilirsin.", "You can change this in Settings > Lock.")
        case .newFirst: return loc("Kilitli içerik için 4 haneli bir şifre seç. Unutursan uygulamayı silip yeniden kurman gerekir.",
                                   "Choose a 4-digit PIN for locked content. If you forget it, you'll need to delete and reinstall the app.")
        case .newSecond: return loc("Doğrulamak için aynı şifreyi gir.", "Enter the same PIN to confirm.")
        }
    }

    private var keypad: some View {
        let rows: [[String]] = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["", "0", "⌫"]]
        return VStack(spacing: 14) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 22) {
                    ForEach(row, id: \.self) { key in
                        if key.isEmpty {
                            Color.clear.frame(width: 74, height: 74)
                        } else {
                            Button {
                                press(key)
                            } label: {
                                Group {
                                    if key == "⌫" {
                                        Image(systemName: "delete.left").font(.title2)
                                    } else {
                                        Text(key).font(.system(size: 30, weight: .medium, design: .rounded))
                                    }
                                }
                                .foregroundStyle(theme.text)
                                .frame(width: 74, height: 74)
                                .background(key == "⌫" ? Color.clear : theme.surface, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(key == "⌫" ? loc("Sil", "Delete") : key)
                        }
                    }
                }
            }
        }
    }

    private func press(_ key: String) {
        if key == "⌫" {
            if !entered.isEmpty { entered.removeLast() }
            return
        }
        guard entered.count < 4 else { return }
        message = nil
        entered.append(key)
        if entered.count == 4 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { complete() }
        }
    }

    private func complete() {
        let pin = entered
        switch step {
        case .verify:
            if lock.verify(pin) {
                lock.markUnlocked()
                finish()
            } else {
                fail(loc("Şifre yanlış.", "Wrong PIN."))
            }
        case .newFirst:
            firstNew = pin
            entered = ""
            step = .newSecond
        case .newSecond:
            if pin == firstNew {
                lock.setPin(pin)
                lock.markUnlocked()
                finish()
            } else {
                firstNew = ""
                step = .newFirst
                fail(loc("Şifreler aynı değil, yeniden dene.", "PINs don't match, try again."))
            }
        }
    }

    private func fail(_ text: String) {
        entered = ""
        message = text
        shake.toggle()
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    private func finish() {
        let action = request.action
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { action() }
    }
}

extension View {
    /// Şifre penceresini bu görünümden açar.
    func pinSheet(_ request: Binding<PinRequest?>, lock: LockManager, theme: AppTheme, forceNew: Bool = false) -> some View {
        sheet(item: request) { req in
            PinPadView(request: req, forceNew: forceNew)
                .environmentObject(lock)
                .environment(\.theme, theme)
                .presentationDetents([.large])
        }
    }
}
