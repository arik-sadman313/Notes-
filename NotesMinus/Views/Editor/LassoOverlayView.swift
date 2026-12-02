import UIKit
import PencilKit

struct LassoSelectionInfo: Equatable {
    var bounds: CGRect
    var pkStrokeCount: Int
    var customStrokeCount: Int
    var annotationCount: Int
    var isFreehandRegion: Bool

    var totalItemCount: Int {
        pkStrokeCount + customStrokeCount + annotationCount
    }

    var summaryLabel: String {
        if totalItemCount == 0 {
            return isFreehandRegion ? "Freeform Crop" : "Crop Area"
        }
        var parts: [String] = []
        let strokes = pkStrokeCount + customStrokeCount
        if strokes > 0 { parts.append("\(strokes) stroke\(strokes == 1 ? "" : "s")") }
        if annotationCount > 0 { parts.append("\(annotationCount) item\(annotationCount == 1 ? "" : "s")") }
        return parts.joined(separator: ", ")
    }
}

protocol LassoOverlayHost: AnyObject {
    var currentDrawingForLasso: PKDrawing { get set }
    var currentPageForLasso: NotePage { get set }
    var lassoPageBounds: CGRect { get }
    var isDarkPaperForLasso: Bool { get }
    func lassoDidBeginLiveTransform() -> PageSnapshot
    func lassoDidUpdateLiveState(drawing: PKDrawing, page: NotePage)
    func lassoDidCommitTransform(previousSnapshot: PageSnapshot)
    func lassoRenderSnapshotImage(in rect: CGRect, clipPath: UIBezierPath?) -> UIImage?
    func lassoNotifySelectionChanged(_ info: LassoSelectionInfo?)
}

final class LassoOverlayView: UIView {
    weak var host: LassoOverlayHost?

    var isActive: Bool = false {
        didSet {
            guard isActive != oldValue else { return }
            if !isActive {
                clearSelection()
            }
            setNeedsDisplay()
        }
    }

    var rectSelectionMode: Bool = false
    var includesAnnotations: Bool = true

    private(set) var hasSelection: Bool = false
    private var selectionBounds: CGRect = .zero
    private var freehandPath: UIBezierPath?

    private var selectedPKIndices: Set<Int> = []
    private var selectedCustomIDs: Set<UUID> = []
    private var selectedTextIDs: Set<UUID> = []
    private var selectedStampIDs: Set<UUID> = []
    private var selectedImageIDs: Set<UUID> = []
    private var selectedRevealerIDs: Set<UUID> = []

    // Active drag / scale / draw tracking
    private enum InteractionMode {
        case none
        case drawingMarquee
        case movingSelection
        case scalingSelection
    }

    private enum ScaleCorner {
        case topLeft, topRight, bottomLeft, bottomRight
    }

    private var interactionMode: InteractionMode = .none
    private var activeTouch: UITouch?
    private var activeScaleCorner: ScaleCorner = .bottomRight
    private var marqueePoints: [CGPoint] = []
    private var marqueeStart: CGPoint = .zero
    private var dragStartPoint: CGPoint = .zero
    private var initialBounds: CGRect = .zero
    private var initialFreehandPath: UIBezierPath?
    private var initialSnapshot: PageSnapshot?
    private var initialDrawing: PKDrawing = PKDrawing()
    private var initialPage: NotePage?
    private var dashPhase: CGFloat = 0
    private var dashTimer: Timer?

    private func visibleScaleCorners() -> [ScaleCorner] {
        if selectionBounds.width >= 92 && selectionBounds.height >= 92 {
            return [.bottomRight, .topRight, .bottomLeft, .topLeft]
        }
        return [.bottomRight]
    }

    private func handleCenter(for corner: ScaleCorner) -> CGPoint {
        let pad: CGFloat = 8
        switch corner {
        case .topLeft: return CGPoint(x: selectionBounds.minX - pad, y: selectionBounds.minY - pad)
        case .topRight: return CGPoint(x: selectionBounds.maxX + pad, y: selectionBounds.minY - pad)
        case .bottomLeft: return CGPoint(x: selectionBounds.minX - pad, y: selectionBounds.maxY + pad)
        case .bottomRight: return CGPoint(x: selectionBounds.maxX + pad, y: selectionBounds.maxY + pad)
        }
    }

    private func handleRect(for corner: ScaleCorner) -> CGRect {
        let pt = handleCenter(for: corner)
        return CGRect(x: pt.x - 18, y: pt.y - 18, width: 36, height: 36)
    }

    private func hitScaleCorner(at point: CGPoint) -> ScaleCorner? {
        visibleScaleCorners().first { handleRect(for: $0).contains(point) }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isMultipleTouchEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        dashTimer?.invalidate()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard isActive else { return false }
        return bounds.insetBy(dx: -24, dy: -24).contains(point)
    }

    func shouldYieldScrollPan(at pointInSelf: CGPoint) -> Bool {
        guard isActive else { return false }
        if !hasSelection { return true }
        return selectionBounds.insetBy(dx: -24, dy: -24).contains(pointInSelf)
            || hitScaleCorner(at: pointInSelf) != nil
    }

    func clearSelection() {
        let hadSelection = hasSelection || interactionMode != .none || !marqueePoints.isEmpty
        dashTimer?.invalidate()
        dashTimer = nil
        hasSelection = false
        selectionBounds = .zero
        freehandPath = nil
        marqueePoints.removeAll()
        selectedPKIndices.removeAll()
        selectedCustomIDs.removeAll()
        selectedTextIDs.removeAll()
        selectedStampIDs.removeAll()
        selectedImageIDs.removeAll()
        selectedRevealerIDs.removeAll()
        interactionMode = .none
        if hadSelection {
            setNeedsDisplay()
            host?.lassoNotifySelectionChanged(nil)
        }
    }

    private func startDashAnimation() {
        dashTimer?.invalidate()
        dashTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            guard let self, self.hasSelection else { return }
            self.dashPhase = (self.dashPhase + 1.5).truncatingRemainder(dividingBy: 16)
            self.setNeedsDisplay()
        }
    }

    // MARK: - Touch Handling

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isActive else { return }
        if let existing = activeTouch {
            let inEvent = event?.allTouches?.contains(existing) ?? false
            if existing.phase == .ended || existing.phase == .cancelled || existing.window == nil || !inEvent {
                activeTouch = nil
            } else {
                if existing.type != .pencil, let pencil = (event?.allTouches ?? touches).first(where: { $0.type == .pencil }) {
                    activeTouch = pencil
                }
                return
            }
        }
        let all = event?.allTouches ?? touches
        guard let touch = all.first(where: { $0.type == .pencil }) ?? touches.first else { return }
        activeTouch = touch
        let loc = touch.location(in: self)

        if hasSelection {
            // Prioritize interior moving if clearly inside the box interior;
            // outward resize knobs handle resizing cleanly without hijacking small boxes.
            if let corner = hitScaleCorner(at: loc), hasMovableItems {
                activeScaleCorner = corner
                beginTransformInteraction(mode: .scalingSelection, at: loc)
                return
            }
            if selectionBounds.insetBy(dx: -12, dy: -12).contains(loc) && hasMovableItems {
                beginTransformInteraction(mode: .movingSelection, at: loc)
                return
            }
            // Tapping outside existing selection starts a new marquee
            clearSelection()
        }

        interactionMode = .drawingMarquee
        marqueeStart = loc
        marqueePoints = [loc]
        freehandPath = nil
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isActive, let activeTouch, touches.contains(activeTouch) else { return }
        let loc = activeTouch.location(in: self)

        switch interactionMode {
        case .drawingMarquee:
            if rectSelectionMode {
                marqueePoints = [marqueeStart, loc]
            } else {
                let coalesced = event?.coalescedTouches(for: activeTouch) ?? [activeTouch]
                for item in coalesced {
                    let p = item.location(in: self)
                    if let last = marqueePoints.last, hypot(p.x - last.x, p.y - last.y) >= 3 {
                        marqueePoints.append(p)
                    }
                }
            }
            setNeedsDisplay()

        case .movingSelection:
            applyLiveTranslation(dx: loc.x - dragStartPoint.x, dy: loc.y - dragStartPoint.y)

        case .scalingSelection:
            let anchor: CGPoint
            let cornerPoint: CGPoint
            switch activeScaleCorner {
            case .bottomRight:
                anchor = CGPoint(x: initialBounds.minX, y: initialBounds.minY)
                cornerPoint = CGPoint(x: initialBounds.maxX, y: initialBounds.maxY)
            case .topRight:
                anchor = CGPoint(x: initialBounds.minX, y: initialBounds.maxY)
                cornerPoint = CGPoint(x: initialBounds.maxX, y: initialBounds.minY)
            case .bottomLeft:
                anchor = CGPoint(x: initialBounds.maxX, y: initialBounds.minY)
                cornerPoint = CGPoint(x: initialBounds.minX, y: initialBounds.maxY)
            case .topLeft:
                anchor = CGPoint(x: initialBounds.maxX, y: initialBounds.maxY)
                cornerPoint = CGPoint(x: initialBounds.minX, y: initialBounds.minY)
            }
            let vx = cornerPoint.x - anchor.x
            let vy = cornerPoint.y - anchor.y
            let normSq = max(1.0, vx * vx + vy * vy)
            let curX = vx + (loc.x - dragStartPoint.x)
            let curY = vy + (loc.y - dragStartPoint.y)
            let projScale = (curX * vx + curY * vy) / normSq
            let uniformScale = max(0.25, min(4.0, projScale))
            applyLiveScale(uniformScale, anchor: anchor)

        case .none:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard isActive, let activeTouch, touches.contains(activeTouch) else { return }
        self.activeTouch = nil

        switch interactionMode {
        case .drawingMarquee:
            finalizeMarquee()

        case .movingSelection, .scalingSelection:
            if let snapshot = initialSnapshot {
                host?.lassoDidCommitTransform(previousSnapshot: snapshot)
            }
            initialSnapshot = nil
            initialPage = nil
            initialFreehandPath = nil
            host?.lassoNotifySelectionChanged(currentSelectionInfo())

        case .none:
            break
        }
        interactionMode = .none
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let activeTouch, touches.contains(activeTouch) else { return }
        self.activeTouch = nil
        if interactionMode == .drawingMarquee {
            marqueePoints.removeAll()
            setNeedsDisplay()
        } else if (interactionMode == .movingSelection || interactionMode == .scalingSelection),
                  let snapshot = initialSnapshot {
            host?.lassoDidCommitTransform(previousSnapshot: snapshot)
        }
        initialSnapshot = nil
        initialPage = nil
        initialFreehandPath = nil
        interactionMode = .none
    }

    private var hasMovableItems: Bool {
        !selectedPKIndices.isEmpty
            || !selectedCustomIDs.isEmpty
            || !selectedTextIDs.isEmpty
            || !selectedStampIDs.isEmpty
            || !selectedImageIDs.isEmpty
            || !selectedRevealerIDs.isEmpty
    }

    // MARK: - Marquee Selection Resolution

    private func finalizeMarquee() {
        guard let host else { return }

        let closedPath: UIBezierPath
        let queryRect: CGRect
        if rectSelectionMode {
            guard marqueePoints.count >= 2 else {
                marqueePoints.removeAll()
                setNeedsDisplay()
                return
            }
            let a = marqueePoints[0], b = marqueePoints[marqueePoints.count - 1]
            queryRect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
            guard queryRect.width >= 14 && queryRect.height >= 14 else {
                marqueePoints.removeAll()
                setNeedsDisplay()
                return
            }
            closedPath = UIBezierPath(rect: queryRect)
        } else {
            guard marqueePoints.count >= 4 else {
                marqueePoints.removeAll()
                setNeedsDisplay()
                return
            }
            let path = UIBezierPath()
            path.move(to: marqueePoints[0])
            for pt in marqueePoints.dropFirst() {
                path.addLine(to: pt)
            }
            path.close()
            queryRect = path.bounds
            guard queryRect.width >= 14 || queryRect.height >= 14 else {
                marqueePoints.removeAll()
                setNeedsDisplay()
                return
            }
            closedPath = path
            freehandPath = path
        }

        marqueePoints.removeAll()

        let drawing = host.currentDrawingForLasso
        let page = host.currentPageForLasso
        var unionBounds = CGRect.null

        // 1. PencilKit strokes (sample segments densely so diagonal/crossing strokes are never missed)
        for (idx, stroke) in drawing.strokes.enumerated() {
            let sBounds = stroke.renderBounds
            guard queryRect.intersects(sBounds) else { continue }
            if strokeIntersects(stroke, queryRect: queryRect, path: closedPath, rectMode: rectSelectionMode) {
                selectedPKIndices.insert(idx)
                unionBounds = unionBounds.union(sBounds)
            }
        }

        // 2. Custom vector strokes (including 2-point straight lines & shapes crossing the marquee)
        for stroke in page.customStrokes {
            let pts = stroke.points.map(\.cgPoint)
            guard !pts.isEmpty else { continue }
            let xs = pts.map(\.x), ys = pts.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { continue }
            let pad = max(4, stroke.lineWidth)
            let sRect = CGRect(x: minX - pad, y: minY - pad, width: (maxX - minX) + pad * 2, height: (maxY - minY) + pad * 2)
            guard queryRect.intersects(sRect) else { continue }

            if customStrokeIntersects(stroke, points: pts, boundsRect: sRect, queryRect: queryRect, path: closedPath, rectMode: rectSelectionMode) {
                selectedCustomIDs.insert(stroke.id)
                unionBounds = unionBounds.union(sRect)
            }
        }

        // 3. Page annotations (optional)
        if includesAnnotations {
            for item in page.textBoxes where rectContainsItem(item.frame, queryRect: queryRect, path: closedPath) {
                selectedTextIDs.insert(item.id)
                unionBounds = unionBounds.union(item.frame)
            }
            for item in page.stamps where rectContainsItem(item.frame, queryRect: queryRect, path: closedPath) {
                selectedStampIDs.insert(item.id)
                unionBounds = unionBounds.union(item.frame)
            }
            for item in page.images where rectContainsItem(item.frame, queryRect: queryRect, path: closedPath) {
                selectedImageIDs.insert(item.id)
                unionBounds = unionBounds.union(item.frame)
            }
            for item in page.revealers where rectContainsItem(item.frame, queryRect: queryRect, path: closedPath) {
                selectedRevealerIDs.insert(item.id)
                unionBounds = unionBounds.union(item.frame)
            }
        }

        if hasMovableItems && !unionBounds.isNull {
            selectionBounds = unionBounds.insetBy(dx: -8, dy: -8)
            freehandPath = nil
        } else if queryRect.width >= 24 && queryRect.height >= 24 {
            // Pure PDF/canvas region crop selection
            selectionBounds = queryRect
        } else {
            clearSelection()
            return
        }

        hasSelection = true
        startDashAnimation()
        setNeedsDisplay()
        host.lassoNotifySelectionChanged(currentSelectionInfo())
    }

    private func rectContainsItem(_ frame: CGRect, queryRect: CGRect, path: UIBezierPath) -> Bool {
        if rectSelectionMode {
            return queryRect.intersects(frame)
        }
        return path.contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    private func strokeIntersects(_ stroke: PKStroke, queryRect: CGRect, path: UIBezierPath, rectMode: Bool) -> Bool {
        let count = stroke.path.count
        guard count > 0 else { return false }
        var prev = stroke.path[0].location.applying(stroke.transform)
        if rectMode ? queryRect.contains(prev) : path.contains(prev) { return true }
        for i in 1..<count {
            let cur = stroke.path[i].location.applying(stroke.transform)
            if segmentIntersects(a: prev, b: cur, queryRect: queryRect, path: path, rectMode: rectMode) {
                return true
            }
            prev = cur
        }
        return false
    }

    private func customStrokeIntersects(
        _ stroke: CustomStrokeAnnotation,
        points: [CGPoint],
        boundsRect: CGRect,
        queryRect: CGRect,
        path: UIBezierPath,
        rectMode: Bool
    ) -> Bool {
        if (stroke.shapeKind == .rectangle || stroke.shapeKind == .oval), points.count >= 2 {
            let edges = [
                CGPoint(x: boundsRect.minX, y: boundsRect.minY),
                CGPoint(x: boundsRect.maxX, y: boundsRect.minY),
                CGPoint(x: boundsRect.maxX, y: boundsRect.maxY),
                CGPoint(x: boundsRect.minX, y: boundsRect.maxY),
                CGPoint(x: boundsRect.minX, y: boundsRect.minY)
            ]
            for i in 0..<(edges.count - 1) {
                if segmentIntersects(a: edges[i], b: edges[i + 1], queryRect: queryRect, path: path, rectMode: rectMode) {
                    return true
                }
            }
            let center = CGPoint(x: boundsRect.midX, y: boundsRect.midY)
            return rectMode ? queryRect.contains(center) : path.contains(center)
        }
        guard points.count >= 2 else {
            return points.first.map { rectMode ? queryRect.contains($0) : path.contains($0) } ?? false
        }
        for i in 0..<(points.count - 1) {
            if segmentIntersects(a: points[i], b: points[i + 1], queryRect: queryRect, path: path, rectMode: rectMode) {
                return true
            }
        }
        return false
    }

    private func segmentIntersects(a: CGPoint, b: CGPoint, queryRect: CGRect, path: UIBezierPath, rectMode: Bool) -> Bool {
        let segRect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
        guard queryRect.intersects(segRect.insetBy(dx: -2, dy: -2)) else { return false }
        let dist = hypot(b.x - a.x, b.y - a.y)
        let steps = max(1, Int(ceil(dist / 6.0)))
        for s in 0...steps {
            let t = CGFloat(s) / CGFloat(steps)
            let p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            if rectMode ? queryRect.contains(p) : path.contains(p) {
                return true
            }
        }
        return false
    }

    // MARK: - Live Translation & Scaling

    private func beginTransformInteraction(mode: InteractionMode, at point: CGPoint) {
        guard let host else { return }
        interactionMode = mode
        dragStartPoint = point
        initialBounds = selectionBounds
        initialFreehandPath = freehandPath?.copy() as? UIBezierPath
        initialSnapshot = host.lassoDidBeginLiveTransform()
        initialDrawing = host.currentDrawingForLasso
        initialPage = host.currentPageForLasso
    }

    private func applyLiveTranslation(dx: CGFloat, dy: CGFloat) {
        guard let host, let basePage = initialPage else { return }

        var strokes = initialDrawing.strokes
        let deltaT = CGAffineTransform(translationX: dx, y: dy)
        for idx in selectedPKIndices where strokes.indices.contains(idx) {
            strokes[idx].transform = strokes[idx].transform.concatenating(deltaT)
        }

        var page = basePage
        for i in page.customStrokes.indices where selectedCustomIDs.contains(page.customStrokes[i].id) {
            page.customStrokes[i].points = page.customStrokes[i].points.map {
                CodablePoint(x: $0.x + dx, y: $0.y + dy)
            }
        }
        for i in page.textBoxes.indices where selectedTextIDs.contains(page.textBoxes[i].id) {
            page.textBoxes[i].x += dx
            page.textBoxes[i].y += dy
        }
        for i in page.stamps.indices where selectedStampIDs.contains(page.stamps[i].id) {
            page.stamps[i].x += dx
            page.stamps[i].y += dy
        }
        for i in page.images.indices where selectedImageIDs.contains(page.images[i].id) {
            page.images[i].x += dx
            page.images[i].y += dy
        }
        for i in page.revealers.indices where selectedRevealerIDs.contains(page.revealers[i].id) {
            page.revealers[i].x += dx
            page.revealers[i].y += dy
        }

        selectionBounds = initialBounds.offsetBy(dx: dx, dy: dy)
        host.lassoDidUpdateLiveState(drawing: PKDrawing(strokes: strokes), page: page)
        setNeedsDisplay()
    }

    private func applyLiveScale(_ scale: CGFloat, anchor: CGPoint) {
        guard let host, let basePage = initialPage else { return }

        let ax = anchor.x
        let ay = anchor.y
        let scaleTransform = CGAffineTransform(translationX: -ax, y: -ay)
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: ax, y: ay))

        var strokes = initialDrawing.strokes
        for idx in selectedPKIndices where strokes.indices.contains(idx) {
            strokes[idx].transform = strokes[idx].transform.concatenating(scaleTransform)
        }

        var page = basePage
        for i in page.customStrokes.indices where selectedCustomIDs.contains(page.customStrokes[i].id) {
            page.customStrokes[i].points = page.customStrokes[i].points.map {
                let p = $0.cgPoint.applying(scaleTransform)
                return CodablePoint(p)
            }
            page.customStrokes[i].lineWidth = max(1.0, min(28.0, page.customStrokes[i].lineWidth * scale))
        }
        for i in page.textBoxes.indices where selectedTextIDs.contains(page.textBoxes[i].id) {
            page.textBoxes[i].frame = page.textBoxes[i].frame.applying(scaleTransform)
            page.textBoxes[i].fontSize = max(10, min(72, round(page.textBoxes[i].fontSize * scale * 2) / 2))
        }
        for i in page.stamps.indices where selectedStampIDs.contains(page.stamps[i].id) {
            page.stamps[i].frame = page.stamps[i].frame.applying(scaleTransform)
            page.stamps[i].lineWidth = max(1.0, min(8.0, page.stamps[i].lineWidth * scale))
        }
        for i in page.images.indices where selectedImageIDs.contains(page.images[i].id) {
            page.images[i].frame = page.images[i].frame.applying(scaleTransform)
        }
        for i in page.revealers.indices where selectedRevealerIDs.contains(page.revealers[i].id) {
            page.revealers[i].frame = page.revealers[i].frame.applying(scaleTransform)
        }

        selectionBounds = initialBounds.applying(scaleTransform)
        host.lassoDidUpdateLiveState(drawing: PKDrawing(strokes: strokes), page: page)
        setNeedsDisplay()
    }

    // MARK: - Actions (Recolor, Duplicate, Copy, Cut, Delete, Screenshot)

    func recolorSelection(hex: String) {
        guard let host, hasMovableItems else { return }
        let snapshot = host.lassoDidBeginLiveTransform()
        let uiColor = UIColor.adaptiveInk(hex: hex, onDarkPaper: host.isDarkPaperForLasso)

        var strokes = host.currentDrawingForLasso.strokes
        for idx in selectedPKIndices where strokes.indices.contains(idx) {
            let s = strokes[idx]
            let newInk = PKInk(s.ink.inkType, color: uiColor)
            strokes[idx] = PKStroke(ink: newInk, path: s.path, transform: s.transform, mask: s.mask)
        }

        var page = host.currentPageForLasso
        for i in page.customStrokes.indices where selectedCustomIDs.contains(page.customStrokes[i].id) {
            page.customStrokes[i].colorHex = hex
        }
        for i in page.textBoxes.indices where selectedTextIDs.contains(page.textBoxes[i].id) {
            page.textBoxes[i].colorHex = hex
        }
        for i in page.stamps.indices where selectedStampIDs.contains(page.stamps[i].id) {
            page.stamps[i].colorHex = hex
        }
        for i in page.revealers.indices where selectedRevealerIDs.contains(page.revealers[i].id) {
            page.revealers[i].colorHex = hex
        }

        host.lassoDidUpdateLiveState(drawing: PKDrawing(strokes: strokes), page: page)
        host.lassoDidCommitTransform(previousSnapshot: snapshot)
    }

    func copySelectionToClipboard() {
        guard let host, hasMovableItems else { return }
        let strokes = host.currentDrawingForLasso.strokes
        let copiedPK = selectedPKIndices.sorted().compactMap { strokes.indices.contains($0) ? strokes[$0] : nil }
        let page = host.currentPageForLasso
        let copiedCustom = page.customStrokes.filter { selectedCustomIDs.contains($0.id) }
        let copiedText = page.textBoxes.filter { selectedTextIDs.contains($0.id) }
        let copiedStamps = page.stamps.filter { selectedStampIDs.contains($0.id) }
        let copiedImages = page.images.filter { selectedImageIDs.contains($0.id) }
        let copiedRevealers = page.revealers.filter { selectedRevealerIDs.contains($0.id) }

        CanvasClipboard.shared.store(
            pkStrokes: copiedPK,
            customStrokes: copiedCustom,
            textBoxes: copiedText,
            stamps: copiedStamps,
            images: copiedImages,
            revealers: copiedRevealers,
            boundingRect: selectionBounds
        )
    }

    func cutSelectionToClipboard() {
        copySelectionToClipboard()
        deleteSelection()
    }

    func duplicateSelection() {
        guard let host, hasMovableItems else { return }
        let snapshot = host.lassoDidBeginLiveTransform()
        let offset = CGAffineTransform(translationX: 24, y: 24)

        var strokes = host.currentDrawingForLasso.strokes
        var newPKIndices: Set<Int> = []
        for idx in selectedPKIndices.sorted() where strokes.indices.contains(idx) {
            var dup = strokes[idx]
            dup.transform = dup.transform.concatenating(offset)
            newPKIndices.insert(strokes.count)
            strokes.append(dup)
        }

        var page = host.currentPageForLasso
        var newCustomIDs: Set<UUID> = []
        for s in page.customStrokes where selectedCustomIDs.contains(s.id) {
            var dup = s
            dup.id = UUID()
            dup.points = dup.points.map { CodablePoint(x: $0.x + 24, y: $0.y + 24) }
            page.customStrokes.append(dup)
            newCustomIDs.insert(dup.id)
        }

        var newTextIDs: Set<UUID> = []
        for t in page.textBoxes where selectedTextIDs.contains(t.id) {
            var dup = t
            dup.id = UUID()
            dup.x += 24; dup.y += 24
            page.textBoxes.append(dup)
            newTextIDs.insert(dup.id)
        }

        var newStampIDs: Set<UUID> = []
        for st in page.stamps where selectedStampIDs.contains(st.id) {
            var dup = st
            dup.id = UUID()
            dup.x += 24; dup.y += 24
            page.stamps.append(dup)
            newStampIDs.insert(dup.id)
        }

        var newImageIDs: Set<UUID> = []
        for img in page.images where selectedImageIDs.contains(img.id) {
            var dup = img
            dup.id = UUID()
            dup.x += 24; dup.y += 24
            page.images.append(dup)
            newImageIDs.insert(dup.id)
        }

        var newRevIDs: Set<UUID> = []
        for r in page.revealers where selectedRevealerIDs.contains(r.id) {
            var dup = r
            dup.id = UUID()
            dup.x += 24; dup.y += 24
            page.revealers.append(dup)
            newRevIDs.insert(dup.id)
        }

        selectedPKIndices = newPKIndices
        selectedCustomIDs = newCustomIDs
        selectedTextIDs = newTextIDs
        selectedStampIDs = newStampIDs
        selectedImageIDs = newImageIDs
        selectedRevealerIDs = newRevIDs
        selectionBounds = selectionBounds.offsetBy(dx: 24, dy: 24)

        host.lassoDidUpdateLiveState(drawing: PKDrawing(strokes: strokes), page: page)
        host.lassoDidCommitTransform(previousSnapshot: snapshot)
        setNeedsDisplay()
        host.lassoNotifySelectionChanged(currentSelectionInfo())
    }

    func deleteSelection() {
        guard let host, hasMovableItems else {
            clearSelection()
            return
        }
        let snapshot = host.lassoDidBeginLiveTransform()
        var strokes = host.currentDrawingForLasso.strokes
        for idx in selectedPKIndices.sorted(by: >) where strokes.indices.contains(idx) {
            strokes.remove(at: idx)
        }
        var page = host.currentPageForLasso
        page.customStrokes.removeAll { selectedCustomIDs.contains($0.id) }
        page.textBoxes.removeAll { selectedTextIDs.contains($0.id) }
        page.stamps.removeAll { selectedStampIDs.contains($0.id) }
        page.images.removeAll { selectedImageIDs.contains($0.id) }
        page.revealers.removeAll { selectedRevealerIDs.contains($0.id) }

        host.lassoDidUpdateLiveState(drawing: PKDrawing(strokes: strokes), page: page)
        host.lassoDidCommitTransform(previousSnapshot: snapshot)
        clearSelection()
    }

    func captureSelectionImage() -> UIImage? {
        guard let host, hasSelection, !selectionBounds.isEmpty else { return nil }
        return host.lassoRenderSnapshotImage(in: selectionBounds, clipPath: freehandPath)
    }

    private func currentSelectionInfo() -> LassoSelectionInfo? {
        guard hasSelection else { return nil }
        let annCount = selectedTextIDs.count + selectedStampIDs.count + selectedImageIDs.count + selectedRevealerIDs.count
        return LassoSelectionInfo(
            bounds: selectionBounds,
            pkStrokeCount: selectedPKIndices.count,
            customStrokeCount: selectedCustomIDs.count,
            annotationCount: annCount,
            isFreehandRegion: freehandPath != nil
        )
    }

    // MARK: - Drawing Marquee & Handles

    override func draw(_ rect: CGRect) {
        guard isActive, let cg = UIGraphicsGetCurrentContext() else { return }

        // Live drawing marquee
        if interactionMode == .drawingMarquee {
            cg.saveGState()
            UIColor.systemBlue.setStroke()
            cg.setLineWidth(2.0)
            cg.setLineDash(phase: 0, lengths: [6, 4])

            if rectSelectionMode, marqueePoints.count >= 2 {
                let a = marqueePoints[0], b = marqueePoints[marqueePoints.count - 1]
                let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
                UIColor.systemBlue.withAlphaComponent(0.08).setFill()
                cg.fill(r)
                cg.stroke(r)
            } else if marqueePoints.count >= 2 {
                cg.beginPath()
                cg.move(to: marqueePoints[0])
                for pt in marqueePoints.dropFirst() { cg.addLine(to: pt) }
                cg.strokePath()
            }
            cg.restoreGState()
        }

        // Committed selection box
        if hasSelection {
            cg.saveGState()
            if let freehandPath {
                UIColor.systemBlue.withAlphaComponent(0.07).setFill()
                freehandPath.fill()
                UIColor.systemBlue.setStroke()
                freehandPath.lineWidth = 2.0
                let pattern: [CGFloat] = [7, 5]
                freehandPath.setLineDash(pattern, count: 2, phase: dashPhase)
                freehandPath.stroke()
            } else {
                UIColor.systemBlue.withAlphaComponent(0.06).setFill()
                cg.fill(selectionBounds)
                UIColor.systemBlue.setStroke()
                cg.setLineWidth(2.0)
                cg.setLineDash(phase: dashPhase, lengths: [7, 5])
                cg.stroke(selectionBounds)
            }

            if hasMovableItems {
                for corner in visibleScaleCorners() {
                    let c = handleCenter(for: corner)
                    let isPrimary = (corner == .bottomRight)
                    let radius: CGFloat = isPrimary ? 9.5 : 6.5
                    let knob = CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2)
                    UIColor.systemBlue.setFill()
                    if isPrimary {
                        cg.fillEllipse(in: knob)
                        UIColor.white.setStroke()
                        cg.setLineWidth(2.0)
                        cg.setLineDash(phase: 0, lengths: [])
                        cg.strokeEllipse(in: knob)
                        // Subtle diagonal resize glyph inside primary knob
                        let d: CGFloat = 3.5
                        cg.beginPath()
                        cg.move(to: CGPoint(x: c.x - d, y: c.y - d))
                        cg.addLine(to: CGPoint(x: c.x + d, y: c.y + d))
                        cg.move(to: CGPoint(x: c.x + d - 3.5, y: c.y + d))
                        cg.addLine(to: CGPoint(x: c.x + d, y: c.y + d))
                        cg.addLine(to: CGPoint(x: c.x + d, y: c.y + d - 3.5))
                        cg.setLineWidth(1.6)
                        cg.strokePath()
                    } else {
                        UIColor.white.setFill()
                        cg.fillEllipse(in: knob)
                        UIColor.systemBlue.setStroke()
                        cg.setLineWidth(2.2)
                        cg.setLineDash(phase: 0, lengths: [])
                        cg.strokeEllipse(in: knob)
                    }
                }
            }
            cg.restoreGState()
        }
    }
}
