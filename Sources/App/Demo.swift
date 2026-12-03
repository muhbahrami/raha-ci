import UIKit

enum Demo {
    static var mode: String? {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-shot"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }
    static var items: [Item] {
        guard mode == "result" else { return [] }
        let colors: [UIColor] = [.systemTeal, .systemOrange, .systemPurple, .systemGreen, .systemPink]
        let sizes: [(Int64, Int64)] = [(4_812_000, 612_000), (3_960_000, 540_000), (86_400_000, 11_900_000), (5_210_000, 702_000), (2_870_000, 455_000)]
        return (0..<5).map { i in
            let f = UIGraphicsImageRendererFormat(); f.scale = 1
            let t = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 120), format: f).image { _ in
                colors[i].setFill(); UIRectFill(CGRect(x: 0, y: 0, width: 120, height: 120))
                (["🏞", "🐈", "🎬", "🌅", "🍰"][i] as NSString).draw(at: CGPoint(x: 24, y: 22), withAttributes: [.font: UIFont.systemFont(ofSize: 64)])
            }
            var it = Item(isVideo: i == 2, thumb: t, before: sizes[i].0)
            it.after = sizes[i].1; it.out = URL(fileURLWithPath: "/tmp/x"); it.progress = 1
            return it
        }
    }
}
