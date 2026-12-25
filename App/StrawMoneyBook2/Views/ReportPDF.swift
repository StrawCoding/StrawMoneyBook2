import UIKit

/// 分析 PDF 報表（SMB `AnalysisPrintPage.vue`）。
enum ReportPDF {
    static func write(title: String, lines: [(String, String)]) -> URL? {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("StrawMB-report.pdf")
        do {
            try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { context in
                var y: CGFloat = 0
                func newPage() {
                    context.beginPage()
                    (title as NSString).draw(at: CGPoint(x: 48, y: 48),
                                             withAttributes: [.font: UIFont.boldSystemFont(ofSize: 18)])
                    y = 90
                }
                newPage()
                for (left, right) in lines {
                    if y > 780 { newPage() }
                    let font: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 12)]
                    (left as NSString).draw(at: CGPoint(x: 48, y: y), withAttributes: font)
                    let size = (right as NSString).size(withAttributes: font)
                    (right as NSString).draw(at: CGPoint(x: 547 - size.width, y: y), withAttributes: font)
                    y += 22
                }
            }
            return url
        } catch {
            return nil
        }
    }
}
