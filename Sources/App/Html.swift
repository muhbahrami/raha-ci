import SwiftUI
import UIKit
import WebKit

/// قالبِ HTML برای خروجیِ PDFِ ترجمه‌ها.
enum Html {
    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }
    static func lines(_ s: String) -> String { esc(s).replacingOccurrences(of: "\n", with: "<br>") }
    static func paras(_ s: String) -> String {
        s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .map { "<p>\(esc($0))</p>" }.joined()
    }

    private static let base = """
    <style>
    @page { margin: 0; }
    body { font-family: 'Vazirmatn', -apple-system, sans-serif; color: #1E1530; font-size: 13.5px; line-height: 2; margin: 0; }
    p { margin: 0 0 10px; text-align: justify; }
    .muted { color: #6B5F80; }
    </style>
    """

    /// سندِ ترجمه‌شده: عنوان + پاراگراف‌ها؛ rtl برای فارسی/عربی/اردو.
    static func doc(title: String, text: String, rtl: Bool) -> String {
        let dir = rtl ? "rtl" : "ltr"
        return "<html dir=\"\(dir)\"><head><meta charset=\"utf-8\">" + base + "</head><body style=\"padding:8px 4px\">"
            + "<h3 style=\"margin:0 0 14px\">\(esc(title))</h3>" + paras(text) + "</body></html>"
    }

    /// HTML → PDFِ A4 (روی نخِ اصلی).
    @MainActor static func pdf(_ html: String, name: String) -> URL? {
        let fmt = UIMarkupTextPrintFormatter(markupText: html)
        let r = UIPrintPageRenderer()
        r.addPrintFormatter(fmt, startingAtPageAt: 0)
        let page = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        r.setValue(NSValue(cgRect: page), forKey: "paperRect")
        r.setValue(NSValue(cgRect: page.insetBy(dx: 34, dy: 36)), forKey: "printableRect")
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, page, nil)
        r.prepare(forDrawingPages: NSRange(location: 0, length: r.numberOfPages))
        for i in 0..<max(1, r.numberOfPages) {
            UIGraphicsBeginPDFPage()
            r.drawPage(at: i, in: UIGraphicsGetPDFContextBounds())
        }
        UIGraphicsEndPDFContext()
        let safe = name.replacingOccurrences(of: "/", with: "-").prefix(40)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe).pdf")
        do { try (data as Data).write(to: url); return url } catch { return nil }
    }
}

/// پیش‌نمایشِ HTML.
struct WebPreview: UIViewRepresentable {
    let html: String
    func makeUIView(context: Context) -> WKWebView {
        let w = WKWebView()
        w.isOpaque = false
        w.backgroundColor = .white
        w.scrollView.bounces = false
        return w
    }
    func updateUIView(_ w: WKWebView, context: Context) {
        if context.coordinator.last != html {
            context.coordinator.last = html
            w.loadHTMLString(html, baseURL: nil)
        }
    }
    func makeCoordinator() -> Coord { Coord() }
    final class Coord { var last = "" }
}
