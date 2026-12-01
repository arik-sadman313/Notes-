import UIKit
import PencilKit

enum RecognizedShape {
    case line(start: CGPoint, end: CGPoint)
    case oval(rect: CGRect)
    case rectangle(rect: CGRect)
}

enum ShapeSnapper {
    /// Analyzes raw stroke points and returns a clean geometric shape if the gesture matches
    /// a line, circle/oval, or rectangle; returns nil for general handwriting.
    static func recognize(points: [CGPoint]) -> RecognizedShape? {
        guard points.count >= 6, let first = points.first, let last = points.last else {
            return nil
        }

        let xs = points.map(\.x)
        let ys = points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else {
            return nil
        }
        let bbox = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        let diag = hypot(bbox.width, bbox.height)
        guard diag >= 42 else { return nil }

        // Compute arc length to reject curly/folded handwriting strokes
        var arcLength: CGFloat = 0
        for i in 1..<points.count {
            arcLength += hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y)
        }
        guard arcLength >= 36 else { return nil }

        // 1. Check straight line: distance from start->end vs arc length & perpendicular deviation
        let chord = hypot(last.x - first.x, last.y - first.y)
        if chord >= 40 && (chord / arcLength) >= 0.90 {
            let maxDev = maxPerpendicularDeviation(points: points, a: first, b: last)
            if maxDev <= max(9, chord * 0.065) {
                return .line(start: first, end: last)
            }
        }

        // 2. Closed shape check (start and end within reasonable closure tolerance)
        let closureDist = hypot(last.x - first.x, last.y - first.y)
        guard closureDist <= max(36, diag * 0.28), bbox.width >= 26, bbox.height >= 26 else {
            return nil
        }

        let ellipseError = normalizedEllipseFitError(points: points, in: bbox)
        let rectError = normalizedRectFitError(points: points, in: bbox)

        if rectError < ellipseError && rectError < 0.15 {
            return .rectangle(rect: bbox)
        }

        if ellipseError < 0.17 {
            // Snap nearly-square aspect ratios to a crisp circle
            let aspect = bbox.width / max(1, bbox.height)
            if aspect > 0.82 && aspect < 1.22 {
                let side = (bbox.width + bbox.height) * 0.5
                let circleRect = CGRect(
                    x: bbox.midX - side * 0.5,
                    y: bbox.midY - side * 0.5,
                    width: side,
                    height: side
                )
                return .oval(rect: circleRect)
            }
            return .oval(rect: bbox)
        }

        return nil
    }

    static func makePKStroke(for shape: RecognizedShape, using templateInk: PKInk, width: CGFloat) -> PKStroke {
        let sampledPoints: [CGPoint]
        switch shape {
        case .line(let start, let end):
            let dist = hypot(end.x - start.x, end.y - start.y)
            let steps = max(8, Int(ceil(dist / 6)))
            sampledPoints = (0...steps).map { i in
                let t = CGFloat(i) / CGFloat(steps)
                return CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            }

        case .oval(let rect):
            let count = 72
            let cx = rect.midX, cy = rect.midY
            let rx = rect.width * 0.5, ry = rect.height * 0.5
            sampledPoints = (0...count).map { i in
                let theta = (CGFloat(i) / CGFloat(count)) * 2.0 * .pi
                return CGPoint(x: cx + cos(theta) * rx, y: cy + sin(theta) * ry)
            }

        case .rectangle(let rect):
            let corners = [
                CGPoint(x: rect.minX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.minY),
                CGPoint(x: rect.maxX, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.maxY),
                CGPoint(x: rect.minX, y: rect.minY)
            ]
            var pts: [CGPoint] = []
            for idx in 0..<(corners.count - 1) {
                let a = corners[idx], b = corners[idx + 1]
                let len = hypot(b.x - a.x, b.y - a.y)
                let steps = max(6, Int(ceil(len / 8)))
                for s in 0..<steps {
                    let t = CGFloat(s) / CGFloat(steps)
                    pts.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                }
            }
            pts.append(corners[0])
            sampledPoints = pts
        }

        let size = CGSize(width: width, height: width)
        let controlPoints = sampledPoints.enumerated().map { idx, pt in
            PKStrokePoint(
                location: pt,
                timeOffset: TimeInterval(idx) * 0.005,
                size: size,
                opacity: 1.0,
                force: 1.0,
                azimuth: 0,
                altitude: .pi / 2
            )
        }
        let path = PKStrokePath(controlPoints: controlPoints, creationDate: Date())
        return PKStroke(ink: templateInk, path: path)
    }

    // MARK: - Geometric Fit Metrics

    private static func maxPerpendicularDeviation(points: [CGPoint], a: CGPoint, b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let len = hypot(dx, dy)
        guard len > 0.001 else { return 0 }
        var maxDist: CGFloat = 0
        for p in points {
            let area2 = abs((p.x - a.x) * dy - (p.y - a.y) * dx)
            let d = area2 / len
            if d > maxDist { maxDist = d }
        }
        return maxDist
    }

    private static func normalizedEllipseFitError(points: [CGPoint], in bbox: CGRect) -> CGFloat {
        let cx = bbox.midX, cy = bbox.midY
        let rx = max(1, bbox.width * 0.5)
        let ry = max(1, bbox.height * 0.5)
        var sumErr: CGFloat = 0
        for p in points {
            let nx = (p.x - cx) / rx
            let ny = (p.y - cy) / ry
            let r = hypot(nx, ny)
            sumErr += abs(r - 1.0)
        }
        return sumErr / CGFloat(points.count)
    }

    private static func normalizedRectFitError(points: [CGPoint], in bbox: CGRect) -> CGFloat {
        let normScale = max(1, max(bbox.width, bbox.height) * 0.5)
        var sumErr: CGFloat = 0
        for p in points {
            let dLeft = abs(p.x - bbox.minX)
            let dRight = abs(p.x - bbox.maxX)
            let dTop = abs(p.y - bbox.minY)
            let dBottom = abs(p.y - bbox.maxY)
            let minEdgeDist = min(min(dLeft, dRight), min(dTop, dBottom))
            sumErr += minEdgeDist / normScale
        }
        return sumErr / CGFloat(points.count)
    }
}
