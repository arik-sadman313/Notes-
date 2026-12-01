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

// MARK: - Custom Line & Shape Pens (Single, Dashed, Double, Triple, Wavy, Double Wavy)

enum CustomStrokeRenderer {
    static func draw(_ stroke: CustomStrokeAnnotation, in cg: CGContext) {
        let pts = stroke.points.map(\.cgPoint)
        guard pts.count >= 2 else { return }

        cg.saveGState()
        let color = UIColor(hex: stroke.colorHex).withAlphaComponent(stroke.opacity)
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
            let gap = max(3.2, lineWidth * 1.1)
            let amp = max(2.4, lineWidth * 0.8)
            let wl = max(14, lineWidth * 4.2)
            let upper = generateWavePoints(along: offsetPolyline(points, by: -gap), amplitude: amp, wavelength: wl)
            let lower = generateWavePoints(along: offsetPolyline(points, by: gap), amplitude: amp, wavelength: wl)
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

    private static func generateWavePoints(along points: [CGPoint], amplitude: CGFloat, wavelength: CGFloat) -> [CGPoint] {
        guard points.count >= 2 else { return points }
        var result: [CGPoint] = []
        var totalArc: CGFloat = 0
        let step: CGFloat = 2.5

        for i in 0..<(points.count - 1) {
            let p0 = points[i]
            let p1 = points[i + 1]
            let dx = p1.x - p0.x
            let dy = p1.y - p0.y
            let segLen = hypot(dx, dy)
            guard segLen > 0.01 else { continue }
            let nx = -dy / segLen
            let ny = dx / segLen
            let steps = max(1, Int(ceil(segLen / step)))
            for s in 0..<steps {
                let t = CGFloat(s) / CGFloat(steps)
                let bx = p0.x + dx * t
                let by = p0.y + dy * t
                let arc = totalArc + segLen * t
                let phase = (arc / wavelength) * 2.0 * .pi
                let offset = sin(phase) * amplitude
                result.append(CGPoint(x: bx + nx * offset, y: by + ny * offset))
            }
            totalArc += segLen
        }
        if let last = points.last {
            result.append(last)
        }
        return result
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
