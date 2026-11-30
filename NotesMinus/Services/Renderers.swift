import UIKit
import PDFKit

extension UIColor {
    convenience init(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        if cleaned.count == 6 {
            let r = CGFloat((rgb & 0xFF0000) >> 16) / 255.0
            let g = CGFloat((rgb & 0x00FF00) >> 8) / 255.0
            let b = CGFloat(rgb & 0x0000FF) / 255.0
            self.init(red: r, green: g, blue: b, alpha: 1.0)
        } else {
            self.init(white: 1.0, alpha: 1.0)
        }
    }
}

enum PaperTemplateRenderer {
    static func draw(
        template: PaperTemplate,
        theme: PaperTheme,
        in rect: CGRect,
        context cg: CGContext
    ) {
        cg.saveGState()

        UIColor(hex: theme.backgroundHex).setFill()
        cg.fill(rect)

        let lineColor = UIColor(hex: theme.lineHex)
        lineColor.setStroke()
        lineColor.setFill()

        switch template {
        case .blank:
            break

        case .lined:
            let topMargin: CGFloat = 72
            let spacing: CGFloat = 32
            cg.setLineWidth(1.0)
            var y = topMargin
            while y < rect.height - 32 {
                cg.move(to: CGPoint(x: 32, y: y))
                cg.addLine(to: CGPoint(x: rect.width - 32, y: y))
                y += spacing
            }
            cg.strokePath()

            // Subtle left margin rule
            UIColor.systemRed.withAlphaComponent(0.28).setStroke()
            cg.setLineWidth(1.2)
            cg.move(to: CGPoint(x: 72, y: 0))
            cg.addLine(to: CGPoint(x: 72, y: rect.height))
            cg.strokePath()

        case .grid:
            let spacing: CGFloat = 28
            cg.setLineWidth(0.75)
            var x: CGFloat = spacing
            while x < rect.width {
                cg.move(to: CGPoint(x: x, y: 0))
                cg.addLine(to: CGPoint(x: x, y: rect.height))
                x += spacing
            }
            var y: CGFloat = spacing
            while y < rect.height {
                cg.move(to: CGPoint(x: 0, y: y))
                cg.addLine(to: CGPoint(x: rect.width, y: y))
                y += spacing
            }
            cg.strokePath()

        case .dotted:
            let spacing: CGFloat = 28
            let dotRadius: CGFloat = 1.4
            var y: CGFloat = spacing
            while y < rect.height - spacing / 2 {
                var x: CGFloat = spacing
                while x < rect.width - spacing / 2 {
                    let dotRect = CGRect(
                        x: x - dotRadius,
                        y: y - dotRadius,
                        width: dotRadius * 2,
                        height: dotRadius * 2
                    )
                    cg.fillEllipse(in: dotRect)
                    x += spacing
                }
                y += spacing
            }

        case .cornell:
            let headerY: CGFloat = 92
            let cueX: CGFloat = rect.width * 0.28
            let summaryY: CGFloat = rect.height - 150
            let spacing: CGFloat = 30

            cg.setLineWidth(0.9)
            var y = headerY + spacing
            while y < summaryY {
                cg.move(to: CGPoint(x: cueX + 12, y: y))
                cg.addLine(to: CGPoint(x: rect.width - 28, y: y))
                y += spacing
            }
            cg.strokePath()

            // Structural dividers
            UIColor.systemBlue.withAlphaComponent(0.35).setStroke()
            cg.setLineWidth(1.6)
            cg.move(to: CGPoint(x: 24, y: headerY))
            cg.addLine(to: CGPoint(x: rect.width - 24, y: headerY))
            cg.move(to: CGPoint(x: cueX, y: headerY))
            cg.addLine(to: CGPoint(x: cueX, y: summaryY))
            cg.move(to: CGPoint(x: 24, y: summaryY))
            cg.addLine(to: CGPoint(x: rect.width - 24, y: summaryY))
            cg.strokePath()
        }

        cg.restoreGState()
    }
}

enum PDFPageRenderer {
    static func draw(pdfPage: PDFPage, in rect: CGRect, context cg: CGContext) {
        cg.saveGState()
        cg.translateBy(x: 0, y: rect.height)
        cg.scaleBy(x: 1, y: -1)
        if let cgPage = pdfPage.pageRef {
            let transform = cgPage.getDrawingTransform(
                .cropBox,
                rect: CGRect(origin: .zero, size: rect.size),
                rotate: 0,
                preserveAspectRatio: true
            )
            cg.concatenate(transform)
            cg.drawPDFPage(cgPage)
        } else {
            let pageBounds = pdfPage.bounds(for: .cropBox)
            let scale = min(rect.width / max(1, pageBounds.width), rect.height / max(1, pageBounds.height))
            cg.scaleBy(x: scale, y: scale)
            cg.translateBy(x: -pageBounds.origin.x, y: -pageBounds.origin.y)
            pdfPage.draw(with: .cropBox, to: cg)
        }
        cg.restoreGState()
    }
}
