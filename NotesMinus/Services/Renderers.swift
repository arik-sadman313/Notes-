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

    var hexString: String {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard getRed(&r, green: &g, blue: &b, alpha: &a) else {
            return "#1C1C1E"
        }
        return String(format: "#%02X%02X%02X", Int(round(r * 255)), Int(round(g * 255)), Int(round(b * 255)))
    }

    var perceivedLuminance: CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard getRed(&r, green: &g, blue: &b, alpha: &a) else { return 0.5 }
        return 0.299 * r + 0.587 * g + 0.114 * b
    }

    static func adaptiveInk(hex: String, onDarkPaper: Bool) -> UIColor {
        let base = UIColor(hex: hex)
        if onDarkPaper && base.perceivedLuminance < 0.16 {
            return UIColor(hex: "#F5F5F7")
        }
        if !onDarkPaper && base.perceivedLuminance > 0.92 {
            return UIColor(hex: "#1C1C1E")
        }
        return base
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
            drawRuled(rect: rect, spacing: 28, topMargin: 72, leftMargin: 72, lineColor: lineColor, in: cg)

        case .wideLined:
            drawRuled(rect: rect, spacing: 38, topMargin: 76, leftMargin: 72, lineColor: lineColor, in: cg)

        case .grid:
            drawGrid(rect: rect, spacing: 24, in: cg)

        case .largeGrid:
            drawGrid(rect: rect, spacing: 38, in: cg)

        case .dotted:
            let spacing: CGFloat = 26
            let dotRadius: CGFloat = 1.4
            var y: CGFloat = spacing
            while y < rect.height - spacing * 0.5 {
                var x: CGFloat = spacing
                while x < rect.width - spacing * 0.5 {
                    let dotRect = CGRect(x: x - dotRadius, y: y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
                    cg.fillEllipse(in: dotRect)
                    x += spacing
                }
                y += spacing
            }

        case .cornell:
            let headerY: CGFloat = 88
            let cueX: CGFloat = rect.width * 0.28
            let summaryY: CGFloat = rect.height - 150
            let spacing: CGFloat = 28

            cg.setLineWidth(0.9)
            var y = headerY + spacing
            while y < summaryY {
                cg.move(to: CGPoint(x: cueX + 12, y: y))
                cg.addLine(to: CGPoint(x: rect.width - 28, y: y))
                y += spacing
            }
            cg.strokePath()

            UIColor.systemBlue.withAlphaComponent(0.38).setStroke()
            cg.setLineWidth(1.6)
            cg.move(to: CGPoint(x: 24, y: headerY))
            cg.addLine(to: CGPoint(x: rect.width - 24, y: headerY))
            cg.move(to: CGPoint(x: cueX, y: headerY))
            cg.addLine(to: CGPoint(x: cueX, y: summaryY))
            cg.move(to: CGPoint(x: 24, y: summaryY))
            cg.addLine(to: CGPoint(x: rect.width - 24, y: summaryY))
            cg.strokePath()

        case .musicStaff:
            let staffLineSpacing: CGFloat = 9
            let staffGroupSpacing: CGFloat = 54
            var topY: CGFloat = 82
            cg.setLineWidth(0.9)
            while topY + staffLineSpacing * 4 < rect.height - 48 {
                for line in 0..<5 {
                    let y = topY + CGFloat(line) * staffLineSpacing
                    cg.move(to: CGPoint(x: 42, y: y))
                    cg.addLine(to: CGPoint(x: rect.width - 42, y: y))
                }
                cg.strokePath()
                topY += staffLineSpacing * 4 + staffGroupSpacing
            }

        case .isometric:
            let step: CGFloat = 34
            let dx = step * cos(.pi / 6)
            let dy = step * sin(.pi / 6)
            cg.setLineWidth(0.65)
            // Vertical lines
            var x: CGFloat = 0
            while x <= rect.width {
                cg.move(to: CGPoint(x: x, y: 0))
                cg.addLine(to: CGPoint(x: x, y: rect.height))
                x += dx
            }
            // Diagonal lines (+30 deg and -30 deg)
            let slope = dy / max(1, dx)
            let span = rect.height + rect.width * slope
            var startY: CGFloat = -rect.width * slope
            while startY <= span {
                cg.move(to: CGPoint(x: 0, y: startY))
                cg.addLine(to: CGPoint(x: rect.width, y: startY + rect.width * slope))
                cg.move(to: CGPoint(x: 0, y: startY))
                cg.addLine(to: CGPoint(x: rect.width, y: startY - rect.width * slope))
                startY += step
            }
            cg.strokePath()

        case .twoColumn:
            let headerY: CGFloat = 78
            let midX = rect.width * 0.5
            let spacing: CGFloat = 30
            cg.setLineWidth(0.9)
            var y = headerY + spacing
            while y < rect.height - 32 {
                cg.move(to: CGPoint(x: 30, y: y))
                cg.addLine(to: CGPoint(x: rect.width - 30, y: y))
                y += spacing
            }
            cg.strokePath()

            UIColor.systemIndigo.withAlphaComponent(0.35).setStroke()
            cg.setLineWidth(1.5)
            cg.move(to: CGPoint(x: 30, y: headerY))
            cg.addLine(to: CGPoint(x: rect.width - 30, y: headerY))
            cg.move(to: CGPoint(x: midX, y: 40))
            cg.addLine(to: CGPoint(x: midX, y: rect.height - 32))
            cg.strokePath()

        case .checklist:
            let topMargin: CGFloat = 74
            let spacing: CGFloat = 34
            let boxSize: CGFloat = 15
            cg.setLineWidth(1.0)
            var y = topMargin
            while y < rect.height - 36 {
                let boxRect = CGRect(x: 38, y: y - boxSize - 3, width: boxSize, height: boxSize)
                cg.stroke(boxRect)
                cg.move(to: CGPoint(x: 64, y: y))
                cg.addLine(to: CGPoint(x: rect.width - 34, y: y))
                y += spacing
            }
            cg.strokePath()

        case .dailyPlanner:
            let headerY: CGFloat = 86
            let splitX = rect.width * 0.42
            let rowSpacing: CGFloat = 30
            cg.setLineWidth(0.9)
            var y = headerY + rowSpacing
            var hour = 6
            let labelAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
                .foregroundColor: theme.isDark ? UIColor.lightGray : UIColor.secondaryLabel
            ]
            while y < rect.height - 36 {
                cg.move(to: CGPoint(x: 28, y: y))
                cg.addLine(to: CGPoint(x: rect.width - 28, y: y))
                if hour <= 23 {
                    let str = String(format: "%02d:00", hour)
                    (str as NSString).draw(at: CGPoint(x: 32, y: y - 16), withAttributes: labelAttrs)
                    hour += 1
                }
                y += rowSpacing
            }
            cg.strokePath()

            // Right grid area + TODAY header
            UIColor.systemOrange.withAlphaComponent(0.42).setStroke()
            cg.setLineWidth(1.6)
            cg.move(to: CGPoint(x: 28, y: headerY))
            cg.addLine(to: CGPoint(x: rect.width - 28, y: headerY))
            cg.move(to: CGPoint(x: splitX, y: 40))
            cg.addLine(to: CGPoint(x: splitX, y: rect.height - 32))
            cg.strokePath()

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 13, weight: .bold),
                .foregroundColor: UIColor.systemOrange
            ]
            ("SCHEDULE" as NSString).draw(at: CGPoint(x: 32, y: 58), withAttributes: titleAttrs)
            ("TODAY / NOTES" as NSString).draw(at: CGPoint(x: splitX + 14, y: 58), withAttributes: titleAttrs)
        }

        cg.restoreGState()
    }

    static func drawRightNoteMargin(in marginRect: CGRect, context cg: CGContext) {
        cg.saveGState()
        UIColor(hex: "#FBF9F4").setFill()
        cg.fill(marginRect)

        UIColor.systemGray3.setStroke()
        cg.setLineWidth(1.2)
        cg.move(to: CGPoint(x: marginRect.minX, y: marginRect.minY))
        cg.addLine(to: CGPoint(x: marginRect.minX, y: marginRect.maxY))
        cg.strokePath()

        UIColor(hex: "#DFE4EA").setStroke()
        cg.setLineWidth(0.85)
        var y = marginRect.minY + 56
        while y < marginRect.maxY - 24 {
            cg.move(to: CGPoint(x: marginRect.minX + 14, y: y))
            cg.addLine(to: CGPoint(x: marginRect.maxX - 14, y: y))
            y += 28
        }
        cg.strokePath()
        cg.restoreGState()
    }

    private static func drawRuled(
        rect: CGRect,
        spacing: CGFloat,
        topMargin: CGFloat,
        leftMargin: CGFloat,
        lineColor: UIColor,
        in cg: CGContext
    ) {
        lineColor.setStroke()
        cg.setLineWidth(1.0)
        var y = topMargin
        while y < rect.height - 28 {
            cg.move(to: CGPoint(x: 28, y: y))
            cg.addLine(to: CGPoint(x: rect.width - 28, y: y))
            y += spacing
        }
        cg.strokePath()

        UIColor.systemRed.withAlphaComponent(0.28).setStroke()
        cg.setLineWidth(1.2)
        cg.move(to: CGPoint(x: leftMargin, y: 0))
        cg.addLine(to: CGPoint(x: leftMargin, y: rect.height))
        cg.strokePath()
    }

    private static func drawGrid(rect: CGRect, spacing: CGFloat, in cg: CGContext) {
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
    }
}

enum PDFPageRenderer {
    private static let renderLock = NSLock()

    /// Thread-safe pure CoreGraphics PDF page drawer safe for CATiledLayer background threads.
    static func drawCGPDFPage(
        _ cgPage: CGPDFPage,
        visualSize: CGSize,
        pageTransform: CGAffineTransform,
        in pageRect: CGRect,
        tileClipRect: CGRect,
        context cg: CGContext,
        darkFilter: Bool
    ) {
        renderLock.lock()
        defer { renderLock.unlock() }

        let visW = max(1, visualSize.width)
        let visH = max(1, visualSize.height)
        let scale = min(pageRect.width / visW, pageRect.height / visH)
        let drawW = visW * scale
        let drawH = visH * scale
        let tx = pageRect.minX + (pageRect.width - drawW) * 0.5
        let ty = pageRect.maxY - (pageRect.height - drawH) * 0.5

        cg.saveGState()
        cg.setFillColor(UIColor.white.cgColor)
        cg.fill(tileClipRect)
        cg.clip(to: tileClipRect)
        cg.translateBy(x: tx, y: ty)
        cg.scaleBy(x: scale, y: -scale)
        cg.concatenate(pageTransform)
        cg.drawPDFPage(cgPage)
        cg.restoreGState()

        if darkFilter {
            cg.saveGState()
            cg.setBlendMode(.difference)
            cg.setFillColor(UIColor(white: 0.90, alpha: 1.0).cgColor)
            cg.fill(tileClipRect)
            cg.restoreGState()
        }
    }

    static func draw(pdfPage: PDFPage, in rect: CGRect, context cg: CGContext, darkFilter: Bool = false) {
        let pageBox = pdfPage.bounds(for: .cropBox)
        let isRotated = (pdfPage.rotation % 180) != 0
        let visualSize = CGSize(
            width: max(1, isRotated ? pageBox.height : pageBox.width),
            height: max(1, isRotated ? pageBox.width : pageBox.height)
        )
        let pageTransform = pdfPage.transform(for: .cropBox)

        if let cgPage = pdfPage.pageRef {
            drawCGPDFPage(
                cgPage,
                visualSize: visualSize,
                pageTransform: pageTransform,
                in: rect,
                tileClipRect: rect,
                context: cg,
                darkFilter: darkFilter
            )
        } else {
            renderLock.lock()
            defer { renderLock.unlock() }
            let scale = min(rect.width / visualSize.width, rect.height / visualSize.height)
            let drawW = visualSize.width * scale
            let drawH = visualSize.height * scale
            let tx = rect.minX + (rect.width - drawW) * 0.5
            let ty = rect.maxY - (rect.height - drawH) * 0.5

            cg.saveGState()
            cg.clip(to: rect)
            cg.translateBy(x: tx, y: ty)
            cg.scaleBy(x: scale, y: -scale)
            pdfPage.draw(with: .cropBox, to: cg)
            cg.restoreGState()

            if darkFilter {
                cg.saveGState()
                cg.setBlendMode(.difference)
                UIColor(white: 0.90, alpha: 1.0).setFill()
                cg.fill(rect)
                cg.restoreGState()
            }
        }
    }
}

// MARK: - Vector Stamps (Tables, Math Axes, 3D Shapes, Chemistry, Callouts)

enum StampRenderer {
    static func draw(_ stamp: StampAnnotation, in rect: CGRect, context cg: CGContext, onDarkPaper: Bool = false) {
        cg.saveGState()
        let color = UIColor.adaptiveInk(hex: stamp.colorHex, onDarkPaper: onDarkPaper)
        color.setStroke()
        color.setFill()
        cg.setLineWidth(stamp.lineWidth)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)

        let r = rect.insetBy(dx: 4, dy: 4)
        switch stamp.kind {
        case .table3x3:
            drawTable(rows: 3, cols: 3, in: r, color: color, in: cg)
        case .table4x4:
            drawTable(rows: 4, cols: 4, in: r, color: color, in: cg)
        case .table2x5:
            drawTable(rows: 5, cols: 2, in: r, color: color, in: cg)

        case .coordinateAxes:
            let mid = CGPoint(x: r.midX, y: r.midY)
            cg.move(to: CGPoint(x: r.minX, y: mid.y))
            cg.addLine(to: CGPoint(x: r.maxX, y: mid.y))
            cg.move(to: CGPoint(x: mid.x, y: r.minY))
            cg.addLine(to: CGPoint(x: mid.x, y: r.maxY))
            // Tick marks
            let stepX = r.width / 10
            let stepY = r.height / 10
            for i in -4...4 where i != 0 {
                let tx = mid.x + CGFloat(i) * stepX
                cg.move(to: CGPoint(x: tx, y: mid.y - 4))
                cg.addLine(to: CGPoint(x: tx, y: mid.y + 4))
                let ty = mid.y + CGFloat(i) * stepY
                cg.move(to: CGPoint(x: mid.x - 4, y: ty))
                cg.addLine(to: CGPoint(x: mid.x + 4, y: ty))
            }
            cg.strokePath()
            drawArrowHead(tip: CGPoint(x: r.maxX, y: mid.y), from: CGPoint(x: r.minX, y: mid.y), in: cg)
            drawArrowHead(tip: CGPoint(x: mid.x, y: r.minY), from: CGPoint(x: mid.x, y: r.maxY), in: cg)

        case .numberLine:
            let midY = r.midY
            cg.move(to: CGPoint(x: r.minX, y: midY))
            cg.addLine(to: CGPoint(x: r.maxX, y: midY))
            let ticks = 10
            let dx = (r.width - 24) / CGFloat(ticks)
            for i in 0...ticks {
                let x = r.minX + 12 + CGFloat(i) * dx
                let h: CGFloat = (i == ticks / 2) ? 9 : 5
                cg.move(to: CGPoint(x: x, y: midY - h))
                cg.addLine(to: CGPoint(x: x, y: midY + h))
            }
            cg.strokePath()
            drawArrowHead(tip: CGPoint(x: r.maxX, y: midY), from: CGPoint(x: r.minX, y: midY), in: cg)
            drawArrowHead(tip: CGPoint(x: r.minX, y: midY), from: CGPoint(x: r.maxX, y: midY), in: cg)

        case .rightTriangle:
            cg.beginPath()
            cg.move(to: CGPoint(x: r.minX, y: r.minY))
            cg.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            cg.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            cg.closePath()
            cg.strokePath()
            let sq = min(16, min(r.width, r.height) * 0.2)
            cg.stroke(CGRect(x: r.minX, y: r.maxY - sq, width: sq, height: sq))

        case .equilateralTriangle:
            cg.beginPath()
            cg.move(to: CGPoint(x: r.midX, y: r.minY))
            cg.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
            cg.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            cg.closePath()
            cg.strokePath()

        case .cube3D:
            let dx = r.width * 0.26
            let dy = r.height * 0.22
            let front = CGRect(x: r.minX, y: r.minY + dy, width: r.width - dx, height: r.height - dy)
            let back = front.offsetBy(dx: dx, dy: -dy)
            cg.stroke(front)
            cg.stroke(back)
            let corners: [(CGPoint, CGPoint)] = [
                (CGPoint(x: front.minX, y: front.minY), CGPoint(x: back.minX, y: back.minY)),
                (CGPoint(x: front.maxX, y: front.minY), CGPoint(x: back.maxX, y: back.minY)),
                (CGPoint(x: front.maxX, y: front.maxY), CGPoint(x: back.maxX, y: back.maxY)),
                (CGPoint(x: front.minX, y: front.maxY), CGPoint(x: back.minX, y: back.maxY))
            ]
            for (a, b) in corners {
                cg.move(to: a)
                cg.addLine(to: b)
            }
            cg.strokePath()

        case .cylinder3D:
            let capH = r.height * 0.24
            let topOval = CGRect(x: r.minX, y: r.minY, width: r.width, height: capH)
            let botOval = CGRect(x: r.minX, y: r.maxY - capH, width: r.width, height: capH)
            cg.strokeEllipse(in: topOval)
            cg.strokeEllipse(in: botOval)
            cg.move(to: CGPoint(x: r.minX, y: topOval.midY))
            cg.addLine(to: CGPoint(x: r.minX, y: botOval.midY))
            cg.move(to: CGPoint(x: r.maxX, y: topOval.midY))
            cg.addLine(to: CGPoint(x: r.maxX, y: botOval.midY))
            cg.strokePath()

        case .benzeneRing:
            drawPolygon(sides: 6, in: r, rotation: -.pi / 6, in: cg)
            let innerRadius = min(r.width, r.height) * 0.27
            let innerRect = CGRect(x: r.midX - innerRadius, y: r.midY - innerRadius, width: innerRadius * 2, height: innerRadius * 2)
            cg.strokeEllipse(in: innerRect)

        case .hexagon:
            drawPolygon(sides: 6, in: r, rotation: 0, in: cg)

        case .arrowRight:
            let p1 = CGPoint(x: r.minX, y: r.midY)
            let p2 = CGPoint(x: r.maxX, y: r.midY)
            cg.move(to: p1)
            cg.addLine(to: p2)
            cg.strokePath()
            drawArrowHead(tip: p2, from: p1, in: cg)

        case .doubleArrow:
            let p1 = CGPoint(x: r.minX, y: r.midY)
            let p2 = CGPoint(x: r.maxX, y: r.midY)
            cg.move(to: p1)
            cg.addLine(to: p2)
            cg.strokePath()
            drawArrowHead(tip: p2, from: p1, in: cg)
            drawArrowHead(tip: p1, from: p2, in: cg)

        case .calloutBubble:
            let bodyRect = CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height - 16)
            let path = UIBezierPath(roundedRect: bodyRect, cornerRadius: 12)
            cg.addPath(path.cgPath)
            cg.strokePath()
            cg.beginPath()
            cg.move(to: CGPoint(x: bodyRect.minX + 24, y: bodyRect.maxY))
            cg.addLine(to: CGPoint(x: bodyRect.minX + 18, y: r.maxY))
            cg.addLine(to: CGPoint(x: bodyRect.minX + 40, y: bodyRect.maxY))
            cg.strokePath()

        case .starBadge:
            drawStar(points: 5, in: r, in: cg)

        case .checkmarkBadge:
            cg.strokeEllipse(in: r)
            cg.beginPath()
            cg.move(to: CGPoint(x: r.minX + r.width * 0.25, y: r.midY + r.height * 0.04))
            cg.addLine(to: CGPoint(x: r.minX + r.width * 0.44, y: r.maxY - r.height * 0.28))
            cg.addLine(to: CGPoint(x: r.maxX - r.width * 0.24, y: r.minY + r.height * 0.28))
            cg.strokePath()
        }

        cg.restoreGState()
    }

    private static func drawTable(rows: Int, cols: Int, in rect: CGRect, color: UIColor, in cg: CGContext) {
        let rowH = rect.height / CGFloat(rows)
        let headerRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rowH)
        color.withAlphaComponent(0.12).setFill()
        cg.fill(headerRect)

        cg.stroke(rect)
        let colW = rect.width / CGFloat(cols)
        for c in 1..<cols {
            let x = rect.minX + CGFloat(c) * colW
            cg.move(to: CGPoint(x: x, y: rect.minY))
            cg.addLine(to: CGPoint(x: x, y: rect.maxY))
        }
        for r in 1..<rows {
            let y = rect.minY + CGFloat(r) * rowH
            cg.move(to: CGPoint(x: rect.minX, y: y))
            cg.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        cg.strokePath()
    }

    private static func drawArrowHead(tip: CGPoint, from tail: CGPoint, in cg: CGContext) {
        let angle = atan2(tip.y - tail.y, tip.x - tail.x)
        let len: CGFloat = 11
        let spread: CGFloat = .pi / 6
        cg.beginPath()
        cg.move(to: CGPoint(x: tip.x - len * cos(angle - spread), y: tip.y - len * sin(angle - spread)))
        cg.addLine(to: tip)
        cg.addLine(to: CGPoint(x: tip.x - len * cos(angle + spread), y: tip.y - len * sin(angle + spread)))
        cg.strokePath()
    }

    private static func drawPolygon(sides: Int, in rect: CGRect, rotation: CGFloat, in cg: CGContext) {
        let rad = min(rect.width, rect.height) * 0.48
        let cx = rect.midX, cy = rect.midY
        cg.beginPath()
        for i in 0..<sides {
            let theta = rotation + CGFloat(i) * (2.0 * .pi / CGFloat(sides))
            let pt = CGPoint(x: cx + cos(theta) * rad, y: cy + sin(theta) * rad)
            if i == 0 { cg.move(to: pt) } else { cg.addLine(to: pt) }
        }
        cg.closePath()
        cg.strokePath()
    }

    private static func drawStar(points: Int, in rect: CGRect, in cg: CGContext) {
        let outerR = min(rect.width, rect.height) * 0.48
        let innerR = outerR * 0.42
        let cx = rect.midX, cy = rect.midY
        cg.beginPath()
        for i in 0..<(points * 2) {
            let rad = (i % 2 == 0) ? outerR : innerR
            let theta = -.pi / 2 + CGFloat(i) * (.pi / CGFloat(points))
            let pt = CGPoint(x: cx + cos(theta) * rad, y: cy + sin(theta) * rad)
            if i == 0 { cg.move(to: pt) } else { cg.addLine(to: pt) }
        }
        cg.closePath()
        cg.strokePath()
    }
}

// MARK: - Custom Line & Shape Pens (Single, Dashed, Double, Triple, Wavy, Double Wavy)

enum CustomStrokeRenderer {
    static func draw(_ stroke: CustomStrokeAnnotation, in cg: CGContext, onDarkPaper: Bool = false) {
        let rawPts = stroke.points.map(\.cgPoint)
        guard rawPts.count >= 2 else { return }
        let pts = stroke.shapeKind == .polyline ? smoothPolyline(rawPts) : rawPts

        cg.saveGState()
        let color = UIColor.adaptiveInk(hex: stroke.colorHex, onDarkPaper: onDarkPaper).withAlphaComponent(stroke.opacity)
        cg.setStrokeColor(color.cgColor)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        cg.setLineWidth(stroke.lineWidth)

        if stroke.shapeKind == .rectangle, let first = pts.first, let last = pts.last {
            let rect = CGRect(
                x: min(first.x, last.x),
                y: min(first.y, last.y),
                width: abs(last.x - first.x),
                height: abs(last.y - first.y)
            )
            drawRectShape(rect, style: stroke.style, lineWidth: stroke.lineWidth, in: cg)
        } else if stroke.shapeKind == .oval, let first = pts.first, let last = pts.last {
            let rect = CGRect(
                x: min(first.x, last.x),
                y: min(first.y, last.y),
                width: abs(last.x - first.x),
                height: abs(last.y - first.y)
            )
            drawOvalShape(rect, style: stroke.style, lineWidth: stroke.lineWidth, in: cg)
        } else {
            drawPolyline(pts, style: stroke.style, lineWidth: stroke.lineWidth, in: cg)
        }

        cg.restoreGState()
    }

    static func drawRevealer(_ revealer: RevealerAnnotation, in cg: CGContext, forExport: Bool) {
        let rect = revealer.frame
        let path = UIBezierPath(roundedRect: rect, cornerRadius: 4)
        cg.saveGState()
        let base = UIColor(hex: revealer.colorHex)
        if revealer.isRevealed {
            if !forExport {
                cg.setFillColor(base.withAlphaComponent(0.14).cgColor)
                cg.addPath(path.cgPath)
                cg.fillPath()
                cg.setStrokeColor(base.withAlphaComponent(0.6).cgColor)
                cg.setLineWidth(1.5)
                cg.setLineDash(phase: 0, lengths: [5, 4])
                cg.addPath(path.cgPath)
                cg.strokePath()
            }
        } else {
            cg.setFillColor(base.withAlphaComponent(0.92).cgColor)
            cg.addPath(path.cgPath)
            cg.fillPath()
        }
        cg.restoreGState()
    }

    private static func drawRectShape(_ rect: CGRect, style: CustomStrokeStyle, lineWidth: CGFloat, in cg: CGContext) {
        switch style {
        case .singleLine:
            cg.stroke(rect)
        case .dashedLine:
            cg.setLineDash(phase: 0, lengths: [max(4, lineWidth * 1.4), max(6, lineWidth * 2.4)])
            cg.stroke(rect)
        case .doubleLine:
            let gap = max(2.8, lineWidth * 0.95)
            cg.stroke(rect.insetBy(dx: -gap * 0.5, dy: -gap * 0.5))
            cg.stroke(rect.insetBy(dx: gap * 0.5, dy: gap * 0.5))
        case .tripleLine:
            let gap = max(3.2, lineWidth * 1.1)
            cg.stroke(rect.insetBy(dx: -gap, dy: -gap))
            cg.stroke(rect)
            cg.stroke(rect.insetBy(dx: gap, dy: gap))
        case .wavyLine, .doubleWavyLine:
            let corners = [
                CGPoint(x: rect.minX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.minY)
            ]
            drawPolyline(corners, style: style, lineWidth: lineWidth, in: cg)
        }
    }

    private static func drawOvalShape(_ rect: CGRect, style: CustomStrokeStyle, lineWidth: CGFloat, in cg: CGContext) {
        switch style {
        case .singleLine:
            cg.strokeEllipse(in: rect)
        case .dashedLine:
            cg.setLineDash(phase: 0, lengths: [max(4, lineWidth * 1.4), max(6, lineWidth * 2.4)])
            cg.strokeEllipse(in: rect)
        case .doubleLine:
            let gap = max(2.8, lineWidth * 0.95)
            cg.strokeEllipse(in: rect.insetBy(dx: -gap * 0.5, dy: -gap * 0.5))
            cg.strokeEllipse(in: rect.insetBy(dx: gap * 0.5, dy: gap * 0.5))
        case .tripleLine:
            let gap = max(3.2, lineWidth * 1.1)
            cg.strokeEllipse(in: rect.insetBy(dx: -gap, dy: -gap))
            cg.strokeEllipse(in: rect)
            cg.strokeEllipse(in: rect.insetBy(dx: gap, dy: gap))
        case .wavyLine, .doubleWavyLine:
            let sampled = sampleEllipsePoints(in: rect, count: 64)
            drawPolyline(sampled, style: style, lineWidth: lineWidth, in: cg)
        }
    }

    private static func drawPolyline(_ points: [CGPoint], style: CustomStrokeStyle, lineWidth: CGFloat, in cg: CGContext) {
        switch style {
        case .singleLine:
            strokeSmoothPath(points, in: cg)

        case .dashedLine:
            cg.setLineDash(phase: 0, lengths: [max(2.5, lineWidth * 1.2), max(6.0, lineWidth * 2.4)])
            strokeSmoothPath(points, in: cg)

        case .doubleLine:
            let offset = max(2.8, lineWidth * 0.95)
            strokeSmoothPath(offsetPolyline(points, by: -offset), in: cg)
            strokeSmoothPath(offsetPolyline(points, by: offset), in: cg)

        case .tripleLine:
            let offset = max(3.4, lineWidth * 1.15)
            strokeSmoothPath(offsetPolyline(points, by: -offset), in: cg)
            strokeSmoothPath(points, in: cg)
            strokeSmoothPath(offsetPolyline(points, by: offset), in: cg)

        case .wavyLine:
            let wavePts = generateWavePoints(along: points, amplitude: max(2.8, lineWidth * 0.95), wavelength: max(14, lineWidth * 4.2))
            strokeSmoothPath(wavePts, in: cg)

        case .doubleWavyLine:
            let gap = max(3.2, lineWidth * 1.15)
            let amp = max(2.2, lineWidth * 0.72)
            let wl = max(14, lineWidth * 4.2)
            let (upper, lower) = generateDoubleWavePoints(along: points, gap: gap, amplitude: amp, wavelength: wl)
            strokeSmoothPath(upper, in: cg)
            strokeSmoothPath(lower, in: cg)
        }
    }

    private static func strokeSmoothPath(_ points: [CGPoint], in cg: CGContext) {
        guard points.count >= 2 else { return }
        cg.beginPath()
        cg.move(to: points[0])
        if points.count == 2 {
            cg.addLine(to: points[1])
        } else {
            for i in 1..<(points.count - 1) {
                let mid = CGPoint(
                    x: (points[i].x + points[i + 1].x) * 0.5,
                    y: (points[i].y + points[i + 1].y) * 0.5
                )
                cg.addQuadCurve(to: mid, control: points[i])
            }
            if let last = points.last {
                cg.addLine(to: last)
            }
        }
        cg.strokePath()
    }

    private static func resamplePolyline(_ points: [CGPoint], step: CGFloat = 4.0) -> [CGPoint] {
        guard points.count >= 2 else { return points }
        var out: [CGPoint] = [points[0]]
        for i in 1..<points.count {
            let a = out.last!
            let b = points[i]
            let dist = hypot(b.x - a.x, b.y - a.y)
            if dist >= step {
                let count = Int(floor(dist / step))
                for s in 1...count {
                    let t = CGFloat(s) / CGFloat(count + 1)
                    out.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                }
                out.append(b)
            }
        }
        if let last = points.last, let prev = out.last, hypot(last.x - prev.x, last.y - prev.y) > 0.5 {
            out.append(last)
        }
        return out
    }

    private static func smoothPolyline(_ points: [CGPoint]) -> [CGPoint] {
        let uniform = resamplePolyline(points, step: 4.0)
        guard uniform.count >= 4 else { return uniform }
        var smoothed = uniform
        for _ in 0..<2 {
            var next = [smoothed[0]]
            for i in 1..<(smoothed.count - 1) {
                let p = CGPoint(
                    x: smoothed[i - 1].x * 0.25 + smoothed[i].x * 0.5 + smoothed[i + 1].x * 0.25,
                    y: smoothed[i - 1].y * 0.25 + smoothed[i].y * 0.5 + smoothed[i + 1].y * 0.25
                )
                next.append(p)
            }
            if let last = smoothed.last {
                next.append(last)
            }
            smoothed = next
        }
        return smoothed
    }

    private static func offsetPolyline(_ points: [CGPoint], by distance: CGFloat) -> [CGPoint] {
        guard points.count >= 2 else { return points }
        var result: [CGPoint] = []
        result.reserveCapacity(points.count)
        for i in 0..<points.count {
            let prev = points[max(0, i - 1)]
            let next = points[min(points.count - 1, i + 1)]
            let dx = next.x - prev.x
            let dy = next.y - prev.y
            let len = hypot(dx, dy)
            if len > 0.001 {
                let nx = -dy / len
                let ny = dx / len
                result.append(CGPoint(x: points[i].x + nx * distance, y: points[i].y + ny * distance))
            } else {
                result.append(points[i])
            }
        }
        return result
    }

    private static func vertexNormals(along points: [CGPoint]) -> [CGPoint] {
        guard points.count >= 2 else { return Array(repeating: CGPoint(x: 0, y: 1), count: points.count) }
        var normals: [CGPoint] = []
        normals.reserveCapacity(points.count)
        for i in 0..<points.count {
            let prev = points[max(0, i - 1)]
            let next = points[min(points.count - 1, i + 1)]
            let dx = next.x - prev.x
            let dy = next.y - prev.y
            let len = hypot(dx, dy)
            if len > 0.001 {
                normals.append(CGPoint(x: -dy / len, y: dx / len))
            } else {
                normals.append(normals.last ?? CGPoint(x: 0, y: 1))
            }
        }
        return normals
    }

    private static func generateWavePoints(along points: [CGPoint], amplitude: CGFloat, wavelength: CGFloat) -> [CGPoint] {
        guard points.count >= 2 else { return points }
        let normals = vertexNormals(along: points)
        var result: [CGPoint] = []
        var totalArc: CGFloat = 0
        let step: CGFloat = 2.5

        for i in 0..<(points.count - 1) {
            let p0 = points[i]
            let p1 = points[i + 1]
            let n0 = normals[i]
            let n1 = normals[i + 1]
            let dx = p1.x - p0.x
            let dy = p1.y - p0.y
            let segLen = hypot(dx, dy)
            guard segLen > 0.01 else { continue }
            let steps = max(1, Int(ceil(segLen / step)))
            for s in 0..<steps {
                let t = CGFloat(s) / CGFloat(steps)
                let bx = p0.x + dx * t
                let by = p0.y + dy * t
                var nx = n0.x + (n1.x - n0.x) * t
                var ny = n0.y + (n1.y - n0.y) * t
                let nLen = hypot(nx, ny)
                if nLen > 0.001 { nx /= nLen; ny /= nLen }
                let arc = totalArc + segLen * t
                let phase = (arc / wavelength) * 2.0 * .pi
                let offset = sin(phase) * amplitude
                result.append(CGPoint(x: bx + nx * offset, y: by + ny * offset))
            }
            totalArc += segLen
        }
        if let last = points.last, let ln = normals.last {
            let phase = (totalArc / wavelength) * 2.0 * .pi
            let offset = sin(phase) * amplitude
            result.append(CGPoint(x: last.x + ln.x * offset, y: last.y + ln.y * offset))
        }
        return result
    }

    private static func generateDoubleWavePoints(along points: [CGPoint], gap: CGFloat, amplitude: CGFloat, wavelength: CGFloat) -> ([CGPoint], [CGPoint]) {
        guard points.count >= 2 else { return (points, points) }
        let normals = vertexNormals(along: points)
        var upper: [CGPoint] = []
        var lower: [CGPoint] = []
        var totalArc: CGFloat = 0
        let step: CGFloat = 2.5

        for i in 0..<(points.count - 1) {
            let p0 = points[i]
            let p1 = points[i + 1]
            let n0 = normals[i]
            let n1 = normals[i + 1]
            let dx = p1.x - p0.x
            let dy = p1.y - p0.y
            let segLen = hypot(dx, dy)
            guard segLen > 0.01 else { continue }
            let steps = max(1, Int(ceil(segLen / step)))
            for s in 0..<steps {
                let t = CGFloat(s) / CGFloat(steps)
                let bx = p0.x + dx * t
                let by = p0.y + dy * t
                var nx = n0.x + (n1.x - n0.x) * t
                var ny = n0.y + (n1.y - n0.y) * t
                let nLen = hypot(nx, ny)
                if nLen > 0.001 { nx /= nLen; ny /= nLen }
                let arc = totalArc + segLen * t
                let phase = (arc / wavelength) * 2.0 * .pi
                let wave = sin(phase) * amplitude
                upper.append(CGPoint(x: bx + nx * (wave - gap), y: by + ny * (wave - gap)))
                lower.append(CGPoint(x: bx + nx * (wave + gap), y: by + ny * (wave + gap)))
            }
            totalArc += segLen
        }
        if let last = points.last, let ln = normals.last {
            let phase = (totalArc / wavelength) * 2.0 * .pi
            let wave = sin(phase) * amplitude
            upper.append(CGPoint(x: last.x + ln.x * (wave - gap), y: last.y + ln.y * (wave - gap)))
            lower.append(CGPoint(x: last.x + ln.x * (wave + gap), y: last.y + ln.y * (wave + gap)))
        }
        return (upper, lower)
    }

    private static func sampleEllipsePoints(in rect: CGRect, count: Int) -> [CGPoint] {
        let cx = rect.midX
        let cy = rect.midY
        let rx = rect.width * 0.5
        let ry = rect.height * 0.5
        return (0...count).map { i in
            let theta = (CGFloat(i) / CGFloat(count)) * 2.0 * .pi
            return CGPoint(x: cx + cos(theta) * rx, y: cy + sin(theta) * ry)
        }
    }
}
