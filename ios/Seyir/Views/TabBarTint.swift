import SwiftUI
import UIKit

/// Alt menüde seçili sekme tema renginde olsun. SwiftUI'nin `tint`'i yeni iOS'larda alt menüye işlemiyor;
/// bu yüzden renk doğrudan menünün kendisine verilir. Menü bulunamazsa hiçbir şey değişmez.
struct TabBarTint: UIViewRepresentable {
    let color: Color
    let dim: Color
    /// Sekme değişince yeniden uygulansın diye
    let tab: Int

    func makeUIView(context: Context) -> Probe {
        let v = Probe()
        v.isUserInteractionEnabled = false
        v.isHidden = true
        return v
    }

    func updateUIView(_ v: Probe, context: Context) {
        v.color = UIColor(color)
        v.dim = UIColor(dim)
        v.schedule()
    }

    final class Probe: UIView {
        var color = UIColor.systemOrange
        var dim = UIColor.systemGray

        override func didMoveToWindow() {
            super.didMoveToWindow()
            schedule()
        }

        func schedule() {
            guard window != nil else { return }
            // SwiftUI görünümü kendi ayarladıktan sonra
            for d in [0.0, 0.15, 0.6] {
                DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in self?.apply() }
            }
        }

        private func apply() {
            guard let root = window?.rootViewController, let bar = Probe.find(root)?.tabBar else { return }
            if bar.tintColor != color { bar.tintColor = color }
            if let a = painted(bar.standardAppearance) { bar.standardAppearance = a }
            if let s = bar.scrollEdgeAppearance, let a = painted(s) { bar.scrollEdgeAppearance = a }
            for item in bar.items ?? [] {
                if let s = item.standardAppearance, let a = painted(s) { item.standardAppearance = a }
                if let s = item.scrollEdgeAppearance, let a = painted(s) { item.scrollEdgeAppearance = a }
            }
        }

        /// Renk zaten doğruysa nil (boşuna yeniden çizilmesin)
        private func painted(_ old: UITabBarAppearance) -> UITabBarAppearance? {
            if old.stackedLayoutAppearance.selected.iconColor == color { return nil }
            let a = UITabBarAppearance(barAppearance: old)
            for item in [a.stackedLayoutAppearance, a.inlineLayoutAppearance, a.compactInlineLayoutAppearance] {
                item.selected.iconColor = color
                item.selected.titleTextAttributes = [.foregroundColor: color]
                item.normal.iconColor = dim
                item.normal.titleTextAttributes = [.foregroundColor: dim]
            }
            return a
        }

        private static func find(_ vc: UIViewController) -> UITabBarController? {
            if let t = vc as? UITabBarController { return t }
            for c in vc.children { if let t = find(c) { return t } }
            return nil
        }
    }
}
