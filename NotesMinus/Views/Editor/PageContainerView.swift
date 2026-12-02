import UIKit
import PencilKit
import PDFKit

// MARK: - Unified Page Undo Snapshot

struct PageSnapshot: Equatable {
    var drawingData: Data
    var customStrokes: [CustomStrokeAnnotation]
    var revealers: [RevealerAnnotation]
    var textBoxes: [TextBoxAnnotation]
    var images: [ImageAnnotation]
    var stamps: [StampAnnotation]

    init(
        drawing: PKDrawing,
        customStrokes: [CustomStrokeAnnotation],
        revealers: [RevealerAnnotation],
        textBoxes: [TextBoxAnnotation],
        images: [ImageAnnotation],
        stamps: [StampAnnotation]
    ) {
        self.drawingData = drawing.dataRepresentation()
        self.customStrokes = customStrokes
        self.revealers = revealers
        self.textBoxes = textBoxes
        self.images = images
        self.stamps = stamps
    }
}

struct SelectedAnnotationInfo: Equatable {
    var id: UUID
    var title: String
    var supportsColor: Bool
    var colorHex: String?
    var isTextBox: Bool
}

// MARK: - Pass-Through Annotation Layer

final class PassThroughAnnotationView: UIView {
    var isTextCreationActive = false
    var isDrawModeActive = true

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if isTextCreationActive {
            return bounds.contains(point)
        }
        return bounds.insetBy(dx: -26, dy: -26).contains(point)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if isTextCreationActive {
            return self
        }
        guard let hit = super.hitTest(point, with: event) else {
            return nil
        }
        if hit === self {
            return nil
        }
        if isDrawModeActive {
            if let touches = event?.allTouches,
               touches.contains(where: { $0.type == .pencil && $0.phase != .ended && $0.phase != .cancelled }) {
                return nil
            }
            // In Draw Mode, only direct taps on interactive buttons or selected handles (tag 9901) are handled here;
            // body touches always pass through so images, diagrams, tables, and text boxes accept handwriting over them.
            var cursor: UIView? = hit
            var isInteractiveControl = (hit is UIControl) || (hit.tag == 9901)
            while let view = cursor, view !== self {
                if view is UIControl || view.tag == 9901 {
                    isInteractiveControl = true
                }
                if let tv = view as? AnnotationTextBoxView, !tv.isSelected { return nil }
                if let iv = view as? AnnotationImageView, !iv.isSelected { return nil }
                if let sv = view as? AnnotationStampView, !sv.isSelected { return nil }
                cursor = view.superview
            }
            return isInteractiveControl ? hit : nil
        }
        return hit
    }
}

// MARK: - Background Views

final class PaperTemplateUIView: UIView {
    var template: PaperTemplate = .lined { didSet { setNeedsDisplay() } }
    var theme: PaperTheme = .white { didSet { setNeedsDisplay() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .redraw
        isOpaque = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext() else { return }
        PaperTemplateRenderer.draw(template: template, theme: theme, in: bounds, context: cg)
    }
}

final class RightNoteMarginUIView: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .redraw
        isOpaque = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext() else { return }
        PaperTemplateRenderer.drawRightNoteMargin(in: bounds, context: cg)
    }
}

final class TiledPDFPageUIView: UIView {
    private let cgPage: CGPDFPage?
    private let visualSize: CGSize
    private let pageTransform: CGAffineTransform
    private let fallbackPage: PDFPage

    var darkFilter: Bool {
        didSet {
            if darkFilter != oldValue {
                setNeedsDisplay()
            }
        }
    }

    override class var layerClass: AnyClass {
        CATiledLayer.self
    }

    init(frame: CGRect, pdfPage: PDFPage, darkFilter: Bool) {
        self.fallbackPage = pdfPage
        self.cgPage = pdfPage.pageRef
        let box = pdfPage.bounds(for: .cropBox)
        let isRotated = (pdfPage.rotation % 180) != 0
        self.visualSize = CGSize(
            width: max(1, isRotated ? box.height : box.width),
            height: max(1, isRotated ? box.width : box.height)
        )
        self.pageTransform = pdfPage.transform(for: .cropBox)
        self.darkFilter = darkFilter
        super.init(frame: frame)
        backgroundColor = .white
        isOpaque = true
        contentMode = .redraw
        if let tiledLayer = layer as? CATiledLayer {
            tiledLayer.levelsOfDetail = 4
            tiledLayer.levelsOfDetailBias = 3
            tiledLayer.tileSize = CGSize(width: 512, height: 512)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let scale = window?.screen.scale {
            contentScaleFactor = scale
        }
    }

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext() else { return }
        if let cgPage {
            PDFPageRenderer.drawCGPDFPage(
                cgPage,
                visualSize: visualSize,
                pageTransform: pageTransform,
                in: bounds,
                tileClipRect: rect,
                context: cg,
                darkFilter: darkFilter
            )
        } else {
            PDFPageRenderer.draw(pdfPage: fallbackPage, in: bounds, context: cg, darkFilter: darkFilter)
        }
    }
}

// MARK: - Passive Trackers Over PKCanvasView (Auto-Shape & Simultaneous Custom Eraser)

final class PassiveStrokeTrackerRecognizer: UIGestureRecognizer {
    var trackedPoints: [CGPoint] = []
    var allowsFingerInput: Bool = true
    var isEraserMode: Bool = false
    var didHoldAtEnd: Bool = false
    var onEraserBegin: (() -> Void)?
    var onEraserMove: ((CGPoint) -> Void)?
    var onEraserEnd: ((Bool) -> Void)?

    var isTrackingTouch: Bool {
        trackedTouch != nil
    }

    private var trackedTouch: UITouch?
    private var anchorPoint: CGPoint?
    private var lastMovedTimestamp: TimeInterval = 0

    func resetTracking() {
        trackedTouch = nil
        trackedPoints.removeAll()
        anchorPoint = nil
        didHoldAtEnd = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let existing = trackedTouch {
            let inEvent = event.allTouches?.contains(existing) ?? false
            if existing.phase == .ended || existing.phase == .cancelled || existing.window == nil || !inEvent {
                resetTracking()
            } else {
                return
            }
        }

        let all = event.allTouches ?? touches
        let pencilTouch = all.first(where: { $0.type == .pencil && $0.phase != .ended && $0.phase != .cancelled })
        let chosen: UITouch?
        if let pencilTouch {
            chosen = pencilTouch
        } else if allowsFingerInput && all.count == 1, let single = touches.first {
            chosen = single
        } else {
            chosen = nil
        }

        guard let touch = chosen else {
            trackedTouch = nil
            trackedPoints.removeAll()
            didHoldAtEnd = false
            state = .failed
            return
        }

        trackedTouch = touch
        let loc = touch.location(in: view)
        trackedPoints = [loc]
        anchorPoint = loc
        lastMovedTimestamp = Date().timeIntervalSinceReferenceDate
        didHoldAtEnd = false
        if isEraserMode {
            onEraserBegin?()
            onEraserMove?(loc)
        }
        state = .possible
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch else {
            state = .failed
            return
        }
        if touch.type != .pencil && (event.allTouches?.count ?? 1) > 1 {
            trackedTouch = nil
            trackedPoints.removeAll()
            didHoldAtEnd = false
            if isEraserMode { onEraserEnd?(true) }
            state = .failed
            return
        }
        guard touches.contains(touch) else { return }

        let now = Date().timeIntervalSinceReferenceDate
        let coalesced = event.coalescedTouches(for: touch) ?? [touch]
        for item in coalesced {
            let loc = item.location(in: view)
            trackedPoints.append(loc)
            if let anchor = anchorPoint {
                if hypot(loc.x - anchor.x, loc.y - anchor.y) > 7.5 {
                    anchorPoint = loc
                    lastMovedTimestamp = now
                }
            } else {
                anchorPoint = loc
                lastMovedTimestamp = now
            }
            if isEraserMode {
                onEraserMove?(loc)
            }
        }
        state = .possible
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        let loc = touch.location(in: view)
        trackedPoints.append(loc)
        if isEraserMode {
            onEraserMove?(loc)
        }
        let dwell = Date().timeIntervalSinceReferenceDate - lastMovedTimestamp
        didHoldAtEnd = (dwell >= 0.28)
        trackedTouch = nil
        if isEraserMode {
            onEraserEnd?(false)
        }
        state = .failed // Never block PKCanvasView's own touches
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        trackedTouch = nil
        trackedPoints.removeAll()
        didHoldAtEnd = false
        if isEraserMode {
            onEraserEnd?(true)
        }
        state = .failed
    }
}

// MARK: - Vector Overlay (Custom Line Pens, Vanish Laser & Revealers)

final class CustomInkOverlayView: UIView, UIGestureRecognizerDelegate {
    var customStrokes: [CustomStrokeAnnotation] = [] { didSet { setNeedsDisplay() } }
    var revealers: [RevealerAnnotation] = [] { didSet { setNeedsDisplay() } }

    var activeSlot: DockToolSlot = DockToolSlot.defaultSlots()[0] {
        didSet {
            if activeSlot.kind != oldValue.kind && activeTouch != nil {
                cancelActiveGesture()
            }
        }
    }
    var autoShapeEnabled: Bool = true
    var vanishDuration: Double = 2.0
    var allowsFingerDrawing: Bool = true
    var isDrawModeActive: Bool = true
    var onDarkPaper: Bool = false { didSet { setNeedsDisplay() } }

    var onCustomStrokesChanged: (([CustomStrokeAnnotation]) -> Void)?
    var onRevealersChanged: (([RevealerAnnotation]) -> Void)?
    var onDidBeginStroke: (() -> Void)?

    private var activePoints: [CGPoint] = []
    private var activeTouch: UITouch?
    private var holdAnchorPoint: CGPoint?
    private var lastHoldMoveTime: TimeInterval = 0
    private var laserPoints: [CGPoint] = []
    private var laserFadeTimer: Timer?
    private var laserOpacity: CGFloat = 1.0

    private var revealerOrigin: CGPoint?
    private var revealerCurrent: CGPoint?

    var hasActiveStroke: Bool {
        activeTouch != nil
    }

    func hasRevealer(at point: CGPoint) -> Bool {
        revealerIndex(at: point) != nil
    }

    private lazy var longPressRecognizer: UILongPressGestureRecognizer = {
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        lp.minimumPressDuration = 0.55
        lp.cancelsTouchesInView = false
        lp.delegate = self
        return lp
    }()

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === longPressRecognizer {
            let loc = gestureRecognizer.location(in: self)
            return revealerIndex(at: loc) != nil
        }
        return true
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isMultipleTouchEnabled = true
        addGestureRecognizer(longPressRecognizer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        laserFadeTimer?.invalidate()
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard isDrawModeActive else {
            // In Select/Pan mode, allow tapping/long-pressing an existing revealer directly
            return revealerIndex(at: point) != nil
        }

        // Only handle touches when a custom non-PencilKit tool is active (Custom Lines, Laser, Revealer).
        // For PencilKit pens, erasers, and Lasso, return false so PKCanvasView or LassoOverlayView receives touches!
        if activeSlot.kind == .lasso {
            return false
        }
        if !activeSlot.kind.isPencilKitTool {
            return true
        }
        return false
    }

    @discardableResult
    func eraseCustomStroke(near point: CGPoint, tolerance: CGFloat = 20) -> Bool {
        var didErase = false
        while let idx = customStrokeIndex(near: point, tolerance: tolerance) {
            customStrokes.remove(at: idx)
            didErase = true
        }
        if didErase {
            setNeedsDisplay()
        }
        return didErase
    }

    private func preferredDrawingTouch(from touches: Set<UITouch>, event: UIEvent?) -> UITouch? {
        let all = event?.allTouches ?? touches
        if let pencil = all.first(where: { $0.type == .pencil && $0.phase != .ended && $0.phase != .cancelled }) {
            return pencil
        }
        // Only treat multi-finger non-pencil touches as a pinch/pan cancellation
        let activeFingers = all.filter { $0.phase != .ended && $0.phase != .cancelled }
        if activeFingers.count > 1 {
            return nil
        }
        guard let touch = touches.first else { return nil }
        if !allowsFingerDrawing && touch.type != .pencil && activeSlot.kind != .revealer {
            return nil
        }
        return touch
    }

    private func cancelActiveGesture() {
        activeTouch = nil
        activePoints.removeAll()
        revealerOrigin = nil
        revealerCurrent = nil
        setNeedsDisplay()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if !isDrawModeActive {
            if let touch = touches.first {
                let loc = touch.location(in: self)
                if let idx = revealerIndex(at: loc) {
                    revealers[idx].isRevealed.toggle()
                    onRevealersChanged?(revealers)
                    setNeedsDisplay()
                }
            }
            return
        }

        // If a stroke is already in progress, never let a palm or secondary finger wipe activePoints!
        if let existing = activeTouch {
            let inEvent = event?.allTouches?.contains(existing) ?? false
            if existing.phase == .ended || existing.phase == .cancelled || existing.window == nil || !inEvent {
                cancelActiveGesture()
            } else {
                if existing.type != .pencil, let pencil = touches.first(where: { $0.type == .pencil }) {
                    // Upgrade from accidental finger touch to Apple Pencil cleanly
                    cancelActiveGesture()
                    activeTouch = pencil
                    beginToolGesture(at: pencil.location(in: self))
                }
                return
            }
        }

        guard let touch = preferredDrawingTouch(from: touches, event: event) else {
            return
        }
        activeTouch = touch
        beginToolGesture(at: touch.location(in: self))
    }

    private func beginToolGesture(at loc: CGPoint) {
        onDidBeginStroke?()
        if activeSlot.kind == .revealer {
            if let idx = revealerIndex(at: loc) {
                revealers[idx].isRevealed.toggle()
                onRevealersChanged?(revealers)
                setNeedsDisplay()
                activeTouch = nil
                return
            }
            revealerOrigin = loc
            revealerCurrent = loc
            setNeedsDisplay()
            return
        }

        if activeSlot.kind == .vanishLaser {
            laserFadeTimer?.invalidate()
            laserOpacity = 1.0
            laserPoints = [loc]
            setNeedsDisplay()
            return
        }

        if activeSlot.kind.customStrokeStyle != nil {
            activePoints = [loc]
            holdAnchorPoint = loc
            lastHoldMoveTime = Date().timeIntervalSinceReferenceDate
            setNeedsDisplay()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let activeTouch else { return }
        // If Apple Pencil isn't being used, yield on 2+ simultaneous fingers for pinch/pan
        if activeTouch.type != .pencil {
            let activeFingers = (event?.allTouches ?? touches).filter {
                $0.type != .pencil && $0.phase != .ended && $0.phase != .cancelled
            }
            if activeFingers.count > 1 {
                if let style = activeSlot.kind.customStrokeStyle, activePoints.count >= 6 {
                    let committed = makeCommittedCustomStroke(style: style, rawPoints: activePoints, didHoldAtEnd: false)
                    customStrokes.append(committed)
                    onCustomStrokesChanged?(customStrokes)
                }
                cancelActiveGesture()
                return
            }
        }
        guard touches.contains(activeTouch) else { return }
        let loc = activeTouch.location(in: self)
        let now = Date().timeIntervalSinceReferenceDate

        if activeSlot.kind == .revealer, revealerOrigin != nil {
            revealerCurrent = loc
            setNeedsDisplay()
            return
        }

        if activeSlot.kind == .vanishLaser {
            let coalesced = event?.coalescedTouches(for: activeTouch) ?? [activeTouch]
            for item in coalesced {
                laserPoints.append(item.location(in: self))
            }
            setNeedsDisplay()
            return
        }

        if activeSlot.kind.customStrokeStyle != nil {
            let coalesced = event?.coalescedTouches(for: activeTouch) ?? [activeTouch]
            for item in coalesced {
                let p = item.location(in: self)
                if activePoints.isEmpty {
                    activePoints.append(p)
                } else if let last = activePoints.last, hypot(p.x - last.x, p.y - last.y) >= 1.5 {
                    activePoints.append(p)
                }
                if let anchor = holdAnchorPoint {
                    if hypot(p.x - anchor.x, p.y - anchor.y) > 7.5 {
                        holdAnchorPoint = p
                        lastHoldMoveTime = now
                    }
                } else {
                    holdAnchorPoint = p
                    lastHoldMoveTime = now
                }
            }
            setNeedsDisplay()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let activeTouch, touches.contains(activeTouch) else {
            return
        }
        let loc = activeTouch.location(in: self)
        self.activeTouch = nil

        if activeSlot.kind == .revealer, let origin = revealerOrigin {
            let rawW = abs(loc.x - origin.x)
            let rawH = abs(loc.y - origin.y)
            revealerOrigin = nil
            revealerCurrent = nil
            if rawW >= 14 || rawH >= 14 {
                let targetH = max(24, rawH)
                let targetW = max(36, rawW)
                let rect = CGRect(
                    x: min(origin.x, loc.x),
                    y: min(origin.y, loc.y) - (rawH < 24 ? (24 - rawH) * 0.5 : 0),
                    width: targetW,
                    height: targetH
                )
                let item = RevealerAnnotation(
                    x: rect.origin.x,
                    y: rect.origin.y,
                    width: rect.width,
                    height: rect.height,
                    colorHex: activeSlot.colorHex,
                    isRevealed: false
                )
                revealers.append(item)
                onRevealersChanged?(revealers)
            }
            setNeedsDisplay()
            return
        }

        if activeSlot.kind == .vanishLaser {
            scheduleLaserFade()
            return
        }

        if let style = activeSlot.kind.customStrokeStyle {
            if activePoints.count == 1 {
                activePoints.append(CGPoint(x: loc.x + 1, y: loc.y + 1))
            }
            let heldStill = (Date().timeIntervalSinceReferenceDate - lastHoldMoveTime) >= 0.28
            if activePoints.count >= 2 {
                let committed = makeCommittedCustomStroke(style: style, rawPoints: activePoints, didHoldAtEnd: heldStill)
                customStrokes.append(committed)
                onCustomStrokesChanged?(customStrokes)
            }
            activePoints.removeAll()
            setNeedsDisplay()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let activeTouch, touches.contains(activeTouch) else {
            return
        }
        if let style = activeSlot.kind.customStrokeStyle, activePoints.count >= 4 {
            let committed = makeCommittedCustomStroke(style: style, rawPoints: activePoints, didHoldAtEnd: false)
            customStrokes.append(committed)
            onCustomStrokesChanged?(customStrokes)
        }
        cancelActiveGesture()
        if activeSlot.kind == .vanishLaser {
            scheduleLaserFade()
        }
    }

    @objc private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began else { return }
        let loc = recognizer.location(in: self)
        if let idx = revealerIndex(at: loc) {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            revealers.remove(at: idx)
            onRevealersChanged?(revealers)
            setNeedsDisplay()
        }
    }

    private func scheduleLaserFade() {
        laserFadeTimer?.invalidate()
        let duration = max(0.5, vanishDuration)
        let steps = 20.0
        let interval = duration / steps
        var remaining = steps
        laserFadeTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            remaining -= 1
            if remaining <= 0 {
                timer.invalidate()
                self.laserPoints.removeAll()
                self.laserOpacity = 1.0
            } else {
                self.laserOpacity = CGFloat(remaining / steps)
            }
            self.setNeedsDisplay()
        }
    }

    private func makeCommittedCustomStroke(style: CustomStrokeStyle, rawPoints: [CGPoint], didHoldAtEnd: Bool) -> CustomStrokeAnnotation {
        if autoShapeEnabled, didHoldAtEnd, let snapped = ShapeSnapper.recognize(points: rawPoints) {
            switch snapped {
            case .line(let start, let end):
                return CustomStrokeAnnotation(
                    style: style,
                    shapeKind: .line,
                    points: [CodablePoint(start), CodablePoint(end)],
                    colorHex: activeSlot.colorHex,
                    lineWidth: activeSlot.width,
                    opacity: activeSlot.opacity
                )
            case .rectangle(let rect):
                return CustomStrokeAnnotation(
                    style: style,
                    shapeKind: .rectangle,
                    points: [
                        CodablePoint(CGPoint(x: rect.minX, y: rect.minY)),
                        CodablePoint(CGPoint(x: rect.maxX, y: rect.maxY))
                    ],
                    colorHex: activeSlot.colorHex,
                    lineWidth: activeSlot.width,
                    opacity: activeSlot.opacity
                )
            case .oval(let rect):
                return CustomStrokeAnnotation(
                    style: style,
                    shapeKind: .oval,
                    points: [
                        CodablePoint(CGPoint(x: rect.minX, y: rect.minY)),
                        CodablePoint(CGPoint(x: rect.maxX, y: rect.maxY))
                    ],
                    colorHex: activeSlot.colorHex,
                    lineWidth: activeSlot.width,
                    opacity: activeSlot.opacity
                )
            }
        }

        return CustomStrokeAnnotation(
            style: style,
            shapeKind: .polyline,
            points: rawPoints.map(CodablePoint.init),
            colorHex: activeSlot.colorHex,
            lineWidth: activeSlot.width,
            opacity: activeSlot.opacity
        )
    }

    private func revealerIndex(at point: CGPoint) -> Int? {
        revealers.lastIndex { $0.frame.insetBy(dx: -4, dy: -4).contains(point) }
    }

    private func customStrokeIndex(near point: CGPoint, tolerance: CGFloat) -> Int? {
        for (idx, stroke) in customStrokes.enumerated().reversed() {
            let pts = stroke.points.map(\.cgPoint)
            guard pts.count >= 2 else { continue }
            let wavePad: CGFloat = (stroke.style == .wavyLine || stroke.style == .doubleWavyLine)
                ? max(8, stroke.lineWidth * 2.4)
                : ((stroke.style == .doubleLine || stroke.style == .tripleLine) ? max(6, stroke.lineWidth * 2.0) : 0)
            let hitTol = tolerance + stroke.lineWidth * 0.6 + wavePad

            if stroke.shapeKind == .rectangle, let first = pts.first, let last = pts.last {
                let rect = CGRect(
                    x: min(first.x, last.x),
                    y: min(first.y, last.y),
                    width: abs(last.x - first.x),
                    height: abs(last.y - first.y)
                )
                let corners = [
                    CGPoint(x: rect.minX, y: rect.minY),
                    CGPoint(x: rect.maxX, y: rect.minY),
                    CGPoint(x: rect.maxX, y: rect.maxY),
                    CGPoint(x: rect.minX, y: rect.maxY),
                    CGPoint(x: rect.minX, y: rect.minY)
                ]
                for i in 0..<4 where distanceFromPoint(point, toSegmentA: corners[i], b: corners[i + 1]) <= hitTol {
                    return idx
                }
                continue
            }

            if stroke.shapeKind == .oval, let first = pts.first, let last = pts.last {
                let rect = CGRect(
                    x: min(first.x, last.x),
                    y: min(first.y, last.y),
                    width: abs(last.x - first.x),
                    height: abs(last.y - first.y)
                )
                let steps = 24
                let rx = rect.width * 0.5, ry = rect.height * 0.5
                var prev = CGPoint(x: rect.midX + rx, y: rect.midY)
                for s in 1...steps {
                    let theta = (CGFloat(s) / CGFloat(steps)) * 2.0 * .pi
                    let cur = CGPoint(x: rect.midX + cos(theta) * rx, y: rect.midY + sin(theta) * ry)
                    if distanceFromPoint(point, toSegmentA: prev, b: cur) <= hitTol {
                        return idx
                    }
                    prev = cur
                }
                continue
            }

            for i in 0..<(pts.count - 1) {
                if distanceFromPoint(point, toSegmentA: pts[i], b: pts[i + 1]) <= hitTol {
                    return idx
                }
            }
        }
        return nil
    }

    private func distanceFromPoint(_ p: CGPoint, toSegmentA a: CGPoint, b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq < 0.0001 {
            return hypot(p.x - a.x, p.y - a.y)
        }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext() else { return }

        for stroke in customStrokes {
            CustomStrokeRenderer.draw(stroke, in: cg, onDarkPaper: onDarkPaper)
        }

        if let style = activeSlot.kind.customStrokeStyle, activePoints.count >= 2 {
            let preview = CustomStrokeAnnotation(
                style: style,
                shapeKind: .polyline,
                points: activePoints.map(CodablePoint.init),
                colorHex: activeSlot.colorHex,
                lineWidth: activeSlot.width,
                opacity: activeSlot.opacity
            )
            CustomStrokeRenderer.draw(preview, in: cg, onDarkPaper: onDarkPaper)
        }

        for revealer in revealers {
            CustomStrokeRenderer.drawRevealer(revealer, in: cg, forExport: false)
        }

        if let origin = revealerOrigin, let current = revealerCurrent {
            let previewRect = CGRect(
                x: min(origin.x, current.x),
                y: min(origin.y, current.y),
                width: abs(current.x - origin.x),
                height: abs(current.y - origin.y)
            )
            let preview = RevealerAnnotation(
                x: previewRect.origin.x,
                y: previewRect.origin.y,
                width: max(20, previewRect.width),
                height: max(14, previewRect.height),
                colorHex: activeSlot.colorHex,
                isRevealed: false
            )
            CustomStrokeRenderer.drawRevealer(preview, in: cg, forExport: false)
        }

        if laserPoints.count >= 2 {
            cg.saveGState()
            let laserColor = UIColor(hex: activeSlot.colorHex).withAlphaComponent(laserOpacity)
            cg.setStrokeColor(laserColor.withAlphaComponent(laserOpacity * 0.35).cgColor)
            cg.setLineWidth(max(6, activeSlot.width * 2.2))
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            strokeLaser(laserPoints, in: cg)

            cg.setStrokeColor(laserColor.cgColor)
            cg.setLineWidth(max(2.5, activeSlot.width))
            strokeLaser(laserPoints, in: cg)
            cg.restoreGState()
        }
    }

    private func strokeLaser(_ points: [CGPoint], in cg: CGContext) {
        guard points.count >= 2 else { return }
        cg.beginPath()
        cg.move(to: points[0])
        for pt in points.dropFirst() {
            cg.addLine(to: pt)
        }
        cg.strokePath()
    }
}

// MARK: - Draggable & Resizable Vector Stamp Annotation

final class AnnotationStampView: UIView {
    var model: StampAnnotation
    var onCommitChange: ((StampAnnotation, _ beforeModel: StampAnnotation) -> Void)?
    var onDelete: ((UUID) -> Void)?
    var onSelect: ((UUID) -> Void)?

    private let renderLayerView = StampCanvasSubView()
    private let borderLayer = CAShapeLayer()
    private let resizeHandle = UIView()
    private let deleteButton = UIButton(type: .system)
    private var beforeDragModel: StampAnnotation?

    var isSelected: Bool = false {
        didSet { updateSelectionUI() }
    }

    var onDarkPaper: Bool = false {
        didSet { renderLayerView.onDarkPaper = onDarkPaper }
    }

    func syncLiveModel(_ updated: StampAnnotation) {
        model = updated
        renderLayerView.stamp = updated
        frame = updated.frame
        renderLayerView.setNeedsDisplay()
    }

    init(model: StampAnnotation) {
        self.model = model
        super.init(frame: model.frame)
        backgroundColor = .clear
        clipsToBounds = false
        setupUI()
        setupGestures()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if bounds.contains(point) { return true }
        guard isSelected else { return false }
        return resizeHandle.frame.insetBy(dx: -8, dy: -8).contains(point)
            || deleteButton.frame.insetBy(dx: -8, dy: -8).contains(point)
    }

    private func setupUI() {
        renderLayerView.frame = bounds
        renderLayerView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        renderLayerView.stamp = model
        addSubview(renderLayerView)

        borderLayer.strokeColor = UIColor.systemBlue.cgColor
        borderLayer.fillColor = UIColor.clear.cgColor
        borderLayer.lineWidth = 1.5
        borderLayer.lineDashPattern = [5, 3]
        layer.addSublayer(borderLayer)

        resizeHandle.tag = 9901
        resizeHandle.frame = CGRect(x: bounds.width - 12, y: bounds.height - 12, width: 24, height: 24)
        resizeHandle.backgroundColor = .systemBlue
        resizeHandle.layer.cornerRadius = 12
        resizeHandle.layer.borderColor = UIColor.white.cgColor
        resizeHandle.layer.borderWidth = 2
        resizeHandle.autoresizingMask = [.flexibleLeftMargin, .flexibleTopMargin]
        addSubview(resizeHandle)

        deleteButton.frame = CGRect(x: -12, y: -12, width: 28, height: 28)
        deleteButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        deleteButton.tintColor = .systemRed
        deleteButton.backgroundColor = .white
        deleteButton.layer.cornerRadius = 14
        deleteButton.addTarget(self, action: #selector(handleDelete), for: .touchUpInside)
        addSubview(deleteButton)

        updateSelectionUI()
    }

    private func setupGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
        addGestureRecognizer(pan)

        let resizePan = UIPanGestureRecognizer(target: self, action: #selector(handleResize(_:)))
        resizeHandle.addGestureRecognizer(resizePan)
        pan.require(toFail: resizePan)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        borderLayer.frame = bounds
        borderLayer.path = UIBezierPath(rect: bounds).cgPath
        resizeHandle.frame = CGRect(x: bounds.width - 12, y: bounds.height - 12, width: 24, height: 24)
        renderLayerView.setNeedsDisplay()
    }

    private func updateSelectionUI() {
        borderLayer.isHidden = !isSelected
        resizeHandle.isHidden = !isSelected
        deleteButton.isHidden = !isSelected
    }

    @objc private func handleTap() {
        onSelect?(model.id)
    }

    @objc private func handleDelete() {
        onDelete?(model.id)
    }

    @objc private func handleDrag(_ recognizer: UIPanGestureRecognizer) {
        guard let parent = superview else { return }
        if recognizer.state == .began {
            beforeDragModel = model
            onSelect?(model.id)
        }
        let delta = recognizer.translation(in: parent)
        recognizer.setTranslation(.zero, in: parent)

        var newFrame = frame
        newFrame.origin.x = max(0, min(parent.bounds.width - frame.width, frame.origin.x + delta.x))
        newFrame.origin.y = max(0, min(parent.bounds.height - frame.height, frame.origin.y + delta.y))
        frame = newFrame
        model.frame = newFrame

        if recognizer.state == .ended || recognizer.state == .cancelled {
            let before = beforeDragModel ?? model
            beforeDragModel = nil
            if before != model {
                onCommitChange?(model, before)
            }
        }
    }

    @objc private func handleResize(_ recognizer: UIPanGestureRecognizer) {
        guard let parent = superview else { return }
        if recognizer.state == .began {
            beforeDragModel = model
            onSelect?(model.id)
        }
        let delta = recognizer.translation(in: parent)
        recognizer.setTranslation(.zero, in: parent)

        var newFrame = frame
        newFrame.size.width = max(44, min(parent.bounds.width - frame.origin.x, frame.width + delta.x))
        newFrame.size.height = max(40, min(parent.bounds.height - frame.origin.y, frame.height + delta.y))
        frame = newFrame
        model.frame = newFrame
        renderLayerView.stamp = model

        if recognizer.state == .ended || recognizer.state == .cancelled {
            let before = beforeDragModel ?? model
            beforeDragModel = nil
            if before != model {
                onCommitChange?(model, before)
            }
        }
    }

    private final class StampCanvasSubView: UIView {
        var stamp: StampAnnotation? { didSet { setNeedsDisplay() } }
        var onDarkPaper: Bool = false { didSet { setNeedsDisplay() } }

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isOpaque = false
            contentMode = .redraw
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func draw(_ rect: CGRect) {
            guard let stamp, let cg = UIGraphicsGetCurrentContext() else { return }
            StampRenderer.draw(stamp, in: bounds, context: cg, onDarkPaper: onDarkPaper)
        }
    }
}

// MARK: - Draggable & Resizable Image Annotation

final class AnnotationImageView: UIView {
    var model: ImageAnnotation
    var onCommitChange: ((ImageAnnotation, _ beforeModel: ImageAnnotation) -> Void)?
    var onDelete: ((UUID) -> Void)?
    var onSelect: ((UUID) -> Void)?

    private let imageView = UIImageView()
    private let borderLayer = CAShapeLayer()
    private let resizeHandle = UIView()
    private let deleteButton = UIButton(type: .system)
    private var beforeDragModel: ImageAnnotation?

    var isSelected: Bool = false {
        didSet { updateSelectionUI() }
    }

    init(model: ImageAnnotation, image: UIImage?) {
        self.model = model
        super.init(frame: model.frame)
        clipsToBounds = false
        setupUI(image: image)
        setupGestures()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if bounds.contains(point) { return true }
        guard isSelected else { return false }
        return resizeHandle.frame.insetBy(dx: -8, dy: -8).contains(point)
            || deleteButton.frame.insetBy(dx: -8, dy: -8).contains(point)
    }

    private func setupUI(image: UIImage?) {
        imageView.frame = bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.contentMode = .scaleAspectFit
        imageView.image = image
        imageView.clipsToBounds = true
        addSubview(imageView)

        borderLayer.strokeColor = UIColor.systemBlue.cgColor
        borderLayer.fillColor = UIColor.clear.cgColor
        borderLayer.lineWidth = 1.5
        borderLayer.lineDashPattern = [5, 3]
        layer.addSublayer(borderLayer)

        resizeHandle.tag = 9901
        resizeHandle.frame = CGRect(x: bounds.width - 12, y: bounds.height - 12, width: 24, height: 24)
        resizeHandle.backgroundColor = .systemBlue
        resizeHandle.layer.cornerRadius = 12
        resizeHandle.layer.borderColor = UIColor.white.cgColor
        resizeHandle.layer.borderWidth = 2
        resizeHandle.autoresizingMask = [.flexibleLeftMargin, .flexibleTopMargin]
        addSubview(resizeHandle)

        deleteButton.frame = CGRect(x: -12, y: -12, width: 28, height: 28)
        deleteButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        deleteButton.tintColor = .systemRed
        deleteButton.backgroundColor = .white
        deleteButton.layer.cornerRadius = 14
        deleteButton.addTarget(self, action: #selector(handleDelete), for: .touchUpInside)
        addSubview(deleteButton)

        updateSelectionUI()
    }

    private func setupGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
        addGestureRecognizer(pan)

        let resizePan = UIPanGestureRecognizer(target: self, action: #selector(handleResize(_:)))
        resizeHandle.addGestureRecognizer(resizePan)
        pan.require(toFail: resizePan)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        borderLayer.frame = bounds
        borderLayer.path = UIBezierPath(rect: bounds).cgPath
        resizeHandle.frame = CGRect(x: bounds.width - 12, y: bounds.height - 12, width: 24, height: 24)
    }

    private func updateSelectionUI() {
        borderLayer.isHidden = !isSelected
        resizeHandle.isHidden = !isSelected
        deleteButton.isHidden = !isSelected
    }

    @objc private func handleTap() {
        onSelect?(model.id)
    }

    @objc private func handleDelete() {
        onDelete?(model.id)
    }

    @objc private func handleDrag(_ recognizer: UIPanGestureRecognizer) {
        guard let parent = superview else { return }
        if recognizer.state == .began {
            beforeDragModel = model
            onSelect?(model.id)
        }
        let delta = recognizer.translation(in: parent)
        recognizer.setTranslation(.zero, in: parent)

        var newFrame = frame
        newFrame.origin.x = max(0, min(parent.bounds.width - frame.width, frame.origin.x + delta.x))
        newFrame.origin.y = max(0, min(parent.bounds.height - frame.height, frame.origin.y + delta.y))
        frame = newFrame
        model.frame = newFrame

        if recognizer.state == .ended || recognizer.state == .cancelled {
            let before = beforeDragModel ?? model
            beforeDragModel = nil
            if before != model {
                onCommitChange?(model, before)
            }
        }
    }

    @objc private func handleResize(_ recognizer: UIPanGestureRecognizer) {
        guard let parent = superview else { return }
        if recognizer.state == .began {
            beforeDragModel = model
            onSelect?(model.id)
        }
        let delta = recognizer.translation(in: parent)
        recognizer.setTranslation(.zero, in: parent)

        var newFrame = frame
        newFrame.size.width = max(48, min(parent.bounds.width - frame.origin.x, frame.width + delta.x))
        newFrame.size.height = max(48, min(parent.bounds.height - frame.origin.y, frame.height + delta.y))
        frame = newFrame
        model.frame = newFrame

        if recognizer.state == .ended || recognizer.state == .cancelled {
            let before = beforeDragModel ?? model
            beforeDragModel = nil
            if before != model {
                onCommitChange?(model, before)
            }
        }
    }
}

// MARK: - Draggable & Resizable TextBox / Sticky Note Annotation

final class AnnotationTextBoxView: UIView, UITextViewDelegate {
    var model: TextBoxAnnotation
    var onCommitChange: ((TextBoxAnnotation, _ beforeModel: TextBoxAnnotation) -> Void)?
    var onDelete: ((UUID) -> Void)?
    var onSelect: ((UUID) -> Void)?

    private let textView = UITextView()
    private let placeholderLabel = UILabel()
    private let borderLayer = CAShapeLayer()
    private let dragHandle = UIView()
    private let resizeHandle = UIView()
    private let deleteButton = UIButton(type: .system)

    private var boldButton: UIButton?
    private var beforeEditModel: TextBoxAnnotation?
    private var beforeDragModel: TextBoxAnnotation?

    var isSelected: Bool = false {
        didSet { updateSelectionUI() }
    }

    var onDarkPaper: Bool = false {
        didSet { applyStyling() }
    }

    private let paletteHexes = ["#1C1C1E", "#007AFF", "#FF3B30", "#34C759", "#FF9500", "#AF52DE"]
    private let stickyFills = ["#FFF9C4", "#DDF7E3", "#FCE4EC", "#E3F2FD", "#EDE7F6"]

    init(model: TextBoxAnnotation) {
        self.model = model
        super.init(frame: model.frame)
        clipsToBounds = false
        setupUI()
        setupGestures()
        applyStyling()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if bounds.contains(point) { return true }
        guard isSelected else { return false }
        return dragHandle.frame.insetBy(dx: -8, dy: -8).contains(point)
            || resizeHandle.frame.insetBy(dx: -8, dy: -8).contains(point)
            || deleteButton.frame.insetBy(dx: -8, dy: -8).contains(point)
    }

    private func setupUI() {
        layer.cornerRadius = 10

        textView.frame = bounds.insetBy(dx: 6, dy: 6)
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.backgroundColor = .clear
        textView.text = model.text
        textView.delegate = self
        textView.isScrollEnabled = true
        textView.inputAccessoryView = makeAccessoryToolbar()
        addSubview(textView)

        placeholderLabel.text = "Tap to type..."
        placeholderLabel.font = .systemFont(ofSize: 15)
        placeholderLabel.textColor = .tertiaryLabel
        placeholderLabel.frame = CGRect(x: 11, y: 12, width: max(80, bounds.width - 22), height: 22)
        placeholderLabel.autoresizingMask = [.flexibleWidth]
        addSubview(placeholderLabel)

        borderLayer.strokeColor = UIColor.systemBlue.cgColor
        borderLayer.fillColor = UIColor.clear.cgColor
        borderLayer.lineWidth = 1.5
        borderLayer.lineDashPattern = [5, 3]
        layer.addSublayer(borderLayer)

        dragHandle.tag = 9901
        dragHandle.frame = CGRect(x: bounds.midX - 24, y: -14, width: 48, height: 18)
        dragHandle.backgroundColor = .systemBlue
        dragHandle.layer.cornerRadius = 9
        dragHandle.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin]
        let gripLabel = UILabel(frame: dragHandle.bounds)
        gripLabel.text = "•••"
        gripLabel.textColor = .white
        gripLabel.font = .systemFont(ofSize: 11, weight: .bold)
        gripLabel.textAlignment = .center
        dragHandle.addSubview(gripLabel)
        addSubview(dragHandle)

        resizeHandle.tag = 9901
        resizeHandle.frame = CGRect(x: bounds.width - 12, y: bounds.height - 12, width: 24, height: 24)
        resizeHandle.backgroundColor = .systemBlue
        resizeHandle.layer.cornerRadius = 12
        resizeHandle.layer.borderColor = UIColor.white.cgColor
        resizeHandle.layer.borderWidth = 2
        resizeHandle.autoresizingMask = [.flexibleLeftMargin, .flexibleTopMargin]
        addSubview(resizeHandle)

        deleteButton.frame = CGRect(x: -12, y: -12, width: 28, height: 28)
        deleteButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        deleteButton.tintColor = .systemRed
        deleteButton.backgroundColor = .white
        deleteButton.layer.cornerRadius = 14
        deleteButton.addTarget(self, action: #selector(handleDelete), for: .touchUpInside)
        addSubview(deleteButton)

        updateSelectionUI()
    }

    private func makeAccessoryToolbar() -> UIView {
        let accessory = UIInputView(frame: CGRect(x: 0, y: 0, width: 320, height: 48), inputViewStyle: .keyboard)
        accessory.allowsSelfSizing = false

        var doneConfig = UIButton.Configuration.plain()
        doneConfig.title = "Done"
        doneConfig.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        let doneButton = UIButton(configuration: doneConfig)
        doneButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        doneButton.addTarget(self, action: #selector(finishEditing), for: .touchUpInside)
        doneButton.translatesAutoresizingMaskIntoConstraints = false

        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 8
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false

        let decreaseBtn = makeAccessoryButton(title: "A-", action: #selector(decreaseFont))
        let increaseBtn = makeAccessoryButton(title: "A+", action: #selector(increaseFont))

        let boldBtn = makeAccessoryButton(title: "B", action: #selector(toggleBold))
        boldBtn.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        self.boldButton = boldBtn

        let fillBtn = UIButton(type: .system)
        fillBtn.setImage(UIImage(systemName: "note.text"), for: .normal)
        fillBtn.backgroundColor = UIColor.secondarySystemBackground
        fillBtn.layer.cornerRadius = 8
        fillBtn.addTarget(self, action: #selector(cycleCardBackground), for: .touchUpInside)
        fillBtn.widthAnchor.constraint(equalToConstant: 34).isActive = true
        fillBtn.heightAnchor.constraint(equalToConstant: 32).isActive = true

        stack.addArrangedSubview(decreaseBtn)
        stack.addArrangedSubview(increaseBtn)
        stack.addArrangedSubview(boldBtn)
        stack.addArrangedSubview(fillBtn)

        for (index, hex) in paletteHexes.enumerated() {
            let chip = UIButton(type: .custom)
            chip.tag = index
            chip.backgroundColor = UIColor(hex: hex)
            chip.layer.cornerRadius = 11
            chip.layer.borderWidth = 1.5
            chip.layer.borderColor = UIColor.white.withAlphaComponent(0.8).cgColor
            chip.widthAnchor.constraint(equalToConstant: 22).isActive = true
            chip.heightAnchor.constraint(equalToConstant: 22).isActive = true
            chip.addTarget(self, action: #selector(selectPaletteColor(_:)), for: .touchUpInside)
            stack.addArrangedSubview(chip)
        }

        let trashBtn = UIButton(type: .system)
        trashBtn.setImage(UIImage(systemName: "trash"), for: .normal)
        trashBtn.tintColor = .systemRed
        trashBtn.widthAnchor.constraint(equalToConstant: 32).isActive = true
        trashBtn.heightAnchor.constraint(equalToConstant: 32).isActive = true
        trashBtn.addTarget(self, action: #selector(handleDelete), for: .touchUpInside)
        stack.addArrangedSubview(trashBtn)

        scroll.addSubview(stack)
        accessory.addSubview(scroll)
        accessory.addSubview(doneButton)

        NSLayoutConstraint.activate([
            doneButton.trailingAnchor.constraint(equalTo: accessory.safeAreaLayoutGuide.trailingAnchor, constant: -6),
            doneButton.centerYAnchor.constraint(equalTo: accessory.centerYAnchor),

            scroll.leadingAnchor.constraint(equalTo: accessory.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: doneButton.leadingAnchor, constant: -6),
            scroll.topAnchor.constraint(equalTo: accessory.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: accessory.bottomAnchor),

            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor)
        ])

        return accessory
    }

    private func makeAccessoryButton(title: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        button.layer.cornerRadius = 8
        button.backgroundColor = UIColor.secondarySystemBackground
        button.widthAnchor.constraint(equalToConstant: 34).isActive = true
        button.heightAnchor.constraint(equalToConstant: 32).isActive = true
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    private func applyStyling() {
        let hasStickyFill = (model.backgroundHex != nil && !(model.backgroundHex?.isEmpty ?? true))
        let effectiveDark = onDarkPaper && !hasStickyFill
        overrideUserInterfaceStyle = effectiveDark ? .dark : .light
        textView.font = UIFont.systemFont(
            ofSize: model.fontSize,
            weight: model.isBold ? .bold : .regular
        )
        textView.textColor = UIColor.adaptiveInk(hex: model.colorHex, onDarkPaper: effectiveDark)
        boldButton?.backgroundColor = model.isBold ? UIColor.systemBlue.withAlphaComponent(0.22) : UIColor.secondarySystemBackground
        placeholderLabel.textColor = effectiveDark
            ? UIColor.white.withAlphaComponent(0.45)
            : UIColor.black.withAlphaComponent(0.42)
        placeholderLabel.isHidden = !textView.text.isEmpty || !isSelected
        updateBackgroundAppearance()
    }

    func syncLiveModel(_ updated: TextBoxAnnotation) {
        model = updated
        frame = updated.frame
        applyStyling()
    }

    private func updateBackgroundAppearance() {
        if let bgHex = model.backgroundHex, !bgHex.isEmpty {
            backgroundColor = UIColor(hex: bgHex).withAlphaComponent(0.95)
            layer.borderWidth = isSelected ? 0 : 0.75
            layer.borderColor = UIColor.black.withAlphaComponent(0.10).cgColor
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowOpacity = 0.08
            layer.shadowRadius = 4
            layer.shadowOffset = CGSize(width: 0, height: 2)
        } else {
            backgroundColor = isSelected
                ? (onDarkPaper ? UIColor(white: 0.14, alpha: 0.90) : UIColor(white: 0.99, alpha: 0.94))
                : .clear
            layer.borderWidth = 0
            layer.shadowOpacity = 0
        }
    }

    private func setupGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
        tap.require(toFail: doubleTap)

        let bodyPan = UIPanGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
        addGestureRecognizer(bodyPan)

        let dragPan = UIPanGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
        dragHandle.addGestureRecognizer(dragPan)

        let resizePan = UIPanGestureRecognizer(target: self, action: #selector(handleResize(_:)))
        resizeHandle.addGestureRecognizer(resizePan)
        bodyPan.require(toFail: resizePan)
    }

    @objc private func handleTap() {
        if isSelected {
            beginEditing()
        } else {
            onSelect?(model.id)
        }
    }

    @objc private func handleDoubleTap() {
        beginEditing()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        borderLayer.frame = bounds
        borderLayer.path = UIBezierPath(roundedRect: bounds, cornerRadius: 10).cgPath
        dragHandle.frame = CGRect(x: bounds.midX - 24, y: -14, width: 48, height: 18)
        resizeHandle.frame = CGRect(x: bounds.width - 12, y: bounds.height - 12, width: 24, height: 24)
    }

    private func updateSelectionUI() {
        borderLayer.isHidden = !isSelected
        dragHandle.isHidden = !isSelected
        resizeHandle.isHidden = !isSelected
        deleteButton.isHidden = !isSelected
        placeholderLabel.isHidden = !textView.text.isEmpty || !isSelected
        if !isSelected && textView.isFirstResponder {
            textView.resignFirstResponder()
        }
        textView.isUserInteractionEnabled = isSelected
        updateBackgroundAppearance()
    }

    func beginEditing() {
        onSelect?(model.id)
        textView.isUserInteractionEnabled = true
        textView.becomeFirstResponder()
    }

    @objc private func finishEditing() {
        textView.resignFirstResponder()
    }

    @objc private func decreaseFont() {
        let before = model
        model.fontSize = max(10, model.fontSize - 2)
        applyStyling()
        onCommitChange?(model, before)
        beforeEditModel = model
    }

    @objc private func increaseFont() {
        let before = model
        model.fontSize = min(64, model.fontSize + 2)
        applyStyling()
        onCommitChange?(model, before)
        beforeEditModel = model
    }

    @objc private func toggleBold() {
        let before = model
        model.isBold.toggle()
        applyStyling()
        onCommitChange?(model, before)
        beforeEditModel = model
    }

    @objc private func cycleCardBackground() {
        let before = model
        if let current = model.backgroundHex,
           let idx = stickyFills.firstIndex(of: current) {
            if idx + 1 < stickyFills.count {
                model.backgroundHex = stickyFills[idx + 1]
            } else {
                model.backgroundHex = nil
            }
        } else {
            model.backgroundHex = stickyFills[0]
        }
        applyStyling()
        onCommitChange?(model, before)
        onSelect?(model.id)
        beforeEditModel = model
    }

    @objc private func selectPaletteColor(_ sender: UIButton) {
        guard paletteHexes.indices.contains(sender.tag) else { return }
        let before = model
        model.colorHex = paletteHexes[sender.tag]
        applyStyling()
        onCommitChange?(model, before)
        beforeEditModel = model
    }

    @objc private func handleDelete() {
        textView.resignFirstResponder()
        onDelete?(model.id)
    }

    @objc private func handleDrag(_ recognizer: UIPanGestureRecognizer) {
        guard let parent = superview else { return }
        if recognizer.state == .began {
            beforeDragModel = model
            onSelect?(model.id)
        }
        let delta = recognizer.translation(in: parent)
        recognizer.setTranslation(.zero, in: parent)

        var newFrame = frame
        newFrame.origin.x = max(0, min(parent.bounds.width - frame.width, frame.origin.x + delta.x))
        newFrame.origin.y = max(0, min(parent.bounds.height - frame.height, frame.origin.y + delta.y))
        frame = newFrame
        model.frame = newFrame

        if recognizer.state == .ended || recognizer.state == .cancelled {
            let before = beforeDragModel ?? model
            beforeDragModel = nil
            if before != model {
                onCommitChange?(model, before)
            }
        }
    }

    @objc private func handleResize(_ recognizer: UIPanGestureRecognizer) {
        guard let parent = superview else { return }
        if recognizer.state == .began {
            beforeDragModel = model
            onSelect?(model.id)
        }
        let delta = recognizer.translation(in: parent)
        recognizer.setTranslation(.zero, in: parent)

        var newFrame = frame
        newFrame.size.width = max(80, min(parent.bounds.width - frame.origin.x, frame.width + delta.x))
        newFrame.size.height = max(44, min(parent.bounds.height - frame.origin.y, frame.height + delta.y))
        frame = newFrame
        model.frame = newFrame

        if recognizer.state == .ended || recognizer.state == .cancelled {
            let before = beforeDragModel ?? model
            beforeDragModel = nil
            if before != model {
                onCommitChange?(model, before)
            }
        }
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        beforeEditModel = model
        placeholderLabel.isHidden = !textView.text.isEmpty
        onSelect?(model.id)
    }

    func textViewDidChange(_ textView: UITextView) {
        model.text = textView.text
        placeholderLabel.isHidden = !textView.text.isEmpty
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        model.text = textView.text
        placeholderLabel.isHidden = !textView.text.isEmpty
        let before = beforeEditModel ?? model
        beforeEditModel = nil
        if before != model {
            onCommitChange?(model, before)
        }
    }
}

// MARK: - Isolated Undo PKCanvasView

final class IsolatedPKCanvasView: PKCanvasView {
    private let localUndoManager = UndoManager()

    override var undoManager: UndoManager? {
        localUndoManager
    }

    func clearUndoHistory() {
        localUndoManager.removeAllActions()
    }
}

// MARK: - Complete Single Page Canvas Container

final class PageContainerView: UIView, PKCanvasViewDelegate, UIGestureRecognizerDelegate, LassoOverlayHost {
    private(set) var page: NotePage
    let noteID: UUID
    let store: LibraryStore

    private let backgroundContainer = UIView()
    private var paperTemplateView: PaperTemplateUIView?
    private var tiledPDFView: TiledPDFPageUIView?
    private var rightMarginView: RightNoteMarginUIView?

    private(set) var canvasView = IsolatedPKCanvasView()
    let customInkOverlay = CustomInkOverlayView()
    let annotationLayer = PassThroughAnnotationView()
    let lassoOverlay = LassoOverlayView()
    private let strokeTracker = PassiveStrokeTrackerRecognizer()

    private var textBoxViews: [UUID: AnnotationTextBoxView] = [:]
    private var imageViews: [UUID: AnnotationImageView] = [:]
    private var stampViews: [UUID: AnnotationStampView] = [:]
    private var selectedAnnotationID: UUID?

    private var dockState: ToolDockState
    private var lastAppliedPKSlot: DockToolSlot?
    private var allowsFingerDrawingSetting: Bool = true
    private var isRulerActiveSetting: Bool = false
    private var isRestoringSnapshot = false
    private var isApplyingAutoShape = false
    private var lastDrawingSnapshot = PKDrawing()
    private var preEraserSnapshot: PageSnapshot?
    private var didEraseCustomDuringSwipe = false
    private var didErasePKDuringSwipe = false

    private var undoStack: [PageSnapshot] = []
    private var redoStack: [PageSnapshot] = []
    private var lastCommittedSnapshot: PageSnapshot
    private let maxUndoDepth = 40

    var isTextBoxCreationMode: Bool = false {
        didSet {
            annotationLayer.isTextCreationActive = isTextBoxCreationMode
        }
    }

    var isDrawModeActive: Bool = true {
        didSet {
            annotationLayer.isDrawModeActive = isDrawModeActive
            customInkOverlay.isDrawModeActive = isDrawModeActive
            let useLasso = isDrawModeActive && (dockState.selectedSlot.kind == .lasso)
            lassoOverlay.isActive = useLasso
            let usePKCanvas = isDrawModeActive && dockState.selectedSlot.kind.isPencilKitTool && (dockState.selectedSlot.kind != .lasso)
            if canvasView.isUserInteractionEnabled != usePKCanvas {
                canvasView.isUserInteractionEnabled = usePKCanvas
            }
            if isDrawModeActive && !oldValue {
                endEditing(true)
                selectAnnotation(nil)
            }
        }
    }

    private var isDarkPaper: Bool {
        switch page.kind {
        case .note(_, let theme): return theme.isDark
        case .pdf: return page.pdfDarkFilter
        }
    }

    var onDrawingChanged: ((PKDrawing) -> Void)?
    var onAnnotationsChanged: ((NotePage) -> Void)?
    var onReturnToPenRequested: (() -> Void)?
    var onDidBecomeActive: (() -> Void)?
    var onSnapshotMutated: (() -> Void)?
    var onUndoStateChanged: (() -> Void)?
    var onTextBoxPlaced: (() -> Void)?
    var onSelectionChanged: ((SelectedAnnotationInfo?) -> Void)?
    var onLassoSelectionChanged: ((LassoSelectionInfo?) -> Void)?
    var onCanvasViewReplaced: ((PKCanvasView, PKCanvasView) -> Void)?

    var canUndoPage: Bool { !undoStack.isEmpty }
    var canRedoPage: Bool { !redoStack.isEmpty }

    init(
        page: NotePage,
        noteID: UUID,
        store: LibraryStore,
        dockState: ToolDockState
    ) {
        self.page = page
        self.noteID = noteID
        self.store = store
        self.dockState = dockState

        let initialDrawing = store.loadDrawing(for: page, in: noteID)
        self.lastCommittedSnapshot = PageSnapshot(
            drawing: initialDrawing,
            customStrokes: page.customStrokes,
            revealers: page.revealers,
            textBoxes: page.textBoxes,
            images: page.images,
            stamps: page.stamps
        )

        super.init(frame: CGRect(origin: .zero, size: page.size))
        backgroundColor = .white
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 3)

        rebuildBackground()
        setupAnnotationLayer()
        setupCanvas(initialDrawing: initialDrawing)
        setupCustomInkOverlay()
        setupLassoOverlay()
        rebuildAnnotations()
        applyToolDockState(dockState)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        backgroundContainer.frame = bounds
        canvasView.frame = bounds
        canvasView.contentSize = bounds.size
        customInkOverlay.frame = bounds
        annotationLayer.frame = bounds
        lassoOverlay.frame = bounds
    }

    private func currentSnapshot() -> PageSnapshot {
        PageSnapshot(
            drawing: canvasView.drawing,
            customStrokes: page.customStrokes,
            revealers: page.revealers,
            textBoxes: page.textBoxes,
            images: page.images,
            stamps: page.stamps
        )
    }

    private func pushUndoSnapshot(_ previous: PageSnapshot) {
        let now = currentSnapshot()
        guard previous != now else { return }
        undoStack.append(previous)
        if undoStack.count > maxUndoDepth {
            undoStack.removeFirst(undoStack.count - maxUndoDepth)
        }
        redoStack.removeAll()
        lastCommittedSnapshot = now
        onUndoStateChanged?()
        onSnapshotMutated?()
    }

    func undoPage() -> Bool {
        guard let target = undoStack.popLast() else { return false }
        redoStack.append(currentSnapshot())
        restore(snapshot: target)
        onUndoStateChanged?()
        return true
    }

    func redoPage() -> Bool {
        guard let target = redoStack.popLast() else { return false }
        undoStack.append(currentSnapshot())
        restore(snapshot: target)
        onUndoStateChanged?()
        return true
    }

    private func restore(snapshot: PageSnapshot) {
        isRestoringSnapshot = true
        let restoredDrawing = (try? PKDrawing(data: snapshot.drawingData)) ?? PKDrawing()
        if canvasView.drawing.dataRepresentation() != snapshot.drawingData {
            rebuildPKCanvasView(with: restoredDrawing)
        }
        lastDrawingSnapshot = restoredDrawing

        page.customStrokes = snapshot.customStrokes
        page.revealers = snapshot.revealers
        page.textBoxes = snapshot.textBoxes
        page.images = snapshot.images
        page.stamps = snapshot.stamps

        customInkOverlay.customStrokes = page.customStrokes
        customInkOverlay.revealers = page.revealers
        selectedAnnotationID = nil
        lassoOverlay.clearSelection()
        rebuildAnnotations()

        lastCommittedSnapshot = snapshot
        isRestoringSnapshot = false

        onDrawingChanged?(restoredDrawing)
        onAnnotationsChanged?(page)
    }

    private func rebuildBackground() {
        backgroundContainer.subviews.forEach { $0.removeFromSuperview() }
        paperTemplateView = nil
        tiledPDFView = nil
        rightMarginView = nil

        if backgroundContainer.superview == nil {
            backgroundContainer.frame = bounds
            backgroundContainer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            backgroundContainer.clipsToBounds = true
            backgroundContainer.isUserInteractionEnabled = false
            addSubview(backgroundContainer)
        }

        let baseFrame = CGRect(origin: .zero, size: page.baseContentSize)

        switch page.kind {
        case .note(let template, let theme):
            let pv = PaperTemplateUIView(frame: bounds)
            pv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            pv.template = template
            pv.theme = theme
            backgroundContainer.addSubview(pv)
            self.paperTemplateView = pv

        case .pdf(let pdfFilename, let pageIndex):
            if let pdfDoc = store.pdfDocument(for: pdfFilename, in: noteID),
               let pdfPage = pdfDoc.page(at: pageIndex) {
                let tv = TiledPDFPageUIView(frame: baseFrame, pdfPage: pdfPage, darkFilter: page.pdfDarkFilter)
                backgroundContainer.addSubview(tv)
                self.tiledPDFView = tv
            } else {
                let fallback = PaperTemplateUIView(frame: baseFrame)
                fallback.template = .blank
                fallback.theme = .white
                backgroundContainer.addSubview(fallback)
                self.paperTemplateView = fallback
            }

            if page.rightNoteMargin > 0 {
                let marginFrame = CGRect(x: page.width, y: 0, width: page.rightNoteMargin, height: page.height)
                let mv = RightNoteMarginUIView(frame: marginFrame)
                backgroundContainer.addSubview(mv)
                self.rightMarginView = mv
            }
        }

        let dark = isDarkPaper
        canvasView.overrideUserInterfaceStyle = dark ? .dark : .light
        customInkOverlay.onDarkPaper = dark
        stampViews.values.forEach { $0.onDarkPaper = dark }
        textBoxViews.values.forEach { $0.onDarkPaper = dark }
    }

    private func setupCanvas(initialDrawing: PKDrawing) {
        configurePKCanvasProperties(on: canvasView, drawing: initialDrawing)
        lastDrawingSnapshot = initialDrawing

        strokeTracker.delegate = self
        strokeTracker.onEraserBegin = { [weak self] in
            guard let self else { return }
            self.onDidBecomeActive?()
            self.preEraserSnapshot = self.currentSnapshot()
            self.didEraseCustomDuringSwipe = false
            self.didErasePKDuringSwipe = false
        }
        strokeTracker.onEraserMove = { [weak self] pt in
            guard let self else { return }
            let tol = max(18, self.dockState.selectedSlot.width * 1.15)
            if self.customInkOverlay.eraseCustomStroke(near: pt, tolerance: tol) {
                self.didEraseCustomDuringSwipe = true
            }
        }
        strokeTracker.onEraserEnd = { [weak self] didCancel in
            guard let self else { return }
            let erasedCustom = self.didEraseCustomDuringSwipe
            let erasedPK = self.didErasePKDuringSwipe
            let preSnap = self.preEraserSnapshot
            self.preEraserSnapshot = nil
            self.didEraseCustomDuringSwipe = false
            self.didErasePKDuringSwipe = false

            if erasedCustom {
                self.page.customStrokes = self.customInkOverlay.customStrokes
                if let preSnap {
                    self.pushUndoSnapshot(preSnap)
                }
                self.onAnnotationsChanged?(self.page)
            }
            if !didCancel,
               (erasedCustom || erasedPK),
               self.dockState.returnToPenAfterEraser,
               self.dockState.selectedSlot.kind.isEraser {
                self.onReturnToPenRequested?()
            }
        }
        canvasView.addGestureRecognizer(strokeTracker)
        addSubview(canvasView)
    }

    private func setupCustomInkOverlay() {
        customInkOverlay.frame = bounds
        customInkOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        customInkOverlay.customStrokes = page.customStrokes
        customInkOverlay.revealers = page.revealers
        customInkOverlay.onDarkPaper = isDarkPaper

        customInkOverlay.onDidBeginStroke = { [weak self] in
            self?.onDidBecomeActive?()
            self?.selectAnnotation(nil)
        }

        customInkOverlay.onCustomStrokesChanged = { [weak self] updated in
            guard let self else { return }
            let previous = self.lastCommittedSnapshot
            self.page.customStrokes = updated
            self.pushUndoSnapshot(previous)
            self.onDidBecomeActive?()
            self.onAnnotationsChanged?(self.page)
        }

        customInkOverlay.onRevealersChanged = { [weak self] updated in
            guard let self else { return }
            let previous = self.lastCommittedSnapshot
            self.page.revealers = updated
            self.pushUndoSnapshot(previous)
            self.onDidBecomeActive?()
            self.onAnnotationsChanged?(self.page)
        }

        addSubview(customInkOverlay)
    }

    private func setupAnnotationLayer() {
        annotationLayer.frame = bounds
        annotationLayer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        annotationLayer.backgroundColor = .clear
        addSubview(annotationLayer)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleAnnotationLayerTap(_:)))
        tap.cancelsTouchesInView = false
        annotationLayer.addGestureRecognizer(tap)
    }

    private func setupLassoOverlay() {
        lassoOverlay.frame = bounds
        lassoOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        lassoOverlay.host = self
        addSubview(lassoOverlay)
    }

    @objc private func handleAnnotationLayerTap(_ recognizer: UITapGestureRecognizer) {
        onDidBecomeActive?()
        let location = recognizer.location(in: annotationLayer)

        for (_, view) in textBoxViews where view.frame.insetBy(dx: -16, dy: -16).contains(location) { return }
        for (_, view) in imageViews where view.frame.insetBy(dx: -16, dy: -16).contains(location) { return }
        for (_, view) in stampViews where view.frame.insetBy(dx: -16, dy: -16).contains(location) { return }

        endEditing(true)
        selectAnnotation(nil)

        if isTextBoxCreationMode {
            let width: CGFloat = min(260, bounds.width - 40)
            let clampedX = max(20, min(bounds.width - width - 20, location.x - width * 0.5))
            let clampedY = max(20, min(bounds.height - 100, location.y - 30))
            let newBox = TextBoxAnnotation(text: "", x: clampedX, y: clampedY, width: width, height: 84)
            let previous = lastCommittedSnapshot
            page.textBoxes.append(newBox)
            pushUndoSnapshot(previous)
            rebuildAnnotations()
            selectAnnotation(newBox.id)
            textBoxViews[newBox.id]?.beginEditing()
            onAnnotationsChanged?(page)
            onTextBoxPlaced?()
        }
    }

    func syncPageMetadata(_ updated: NotePage) {
        let kindChanged = (page.kind != updated.kind)
            || (page.pdfDarkFilter != updated.pdfDarkFilter)
            || (page.rightNoteMargin != updated.rightNoteMargin)
            || (page.size != updated.size)

        let oldCustom = page.customStrokes
        let oldRevealers = page.revealers
        let oldText = page.textBoxes
        let oldImages = page.images
        let oldStamps = page.stamps

        self.page = updated
        if kindChanged {
            frame.size = updated.size
            rebuildBackground()
            setNeedsLayout()
            layoutIfNeeded()
            customInkOverlay.setNeedsDisplay()
        }
        if oldCustom != updated.customStrokes || oldRevealers != updated.revealers {
            customInkOverlay.customStrokes = updated.customStrokes
            customInkOverlay.revealers = updated.revealers
        }
        if oldText != updated.textBoxes || oldImages != updated.images || oldStamps != updated.stamps {
            rebuildAnnotations()
        }
        lastCommittedSnapshot = currentSnapshot()
    }

    private func configurePKCanvasProperties(on target: IsolatedPKCanvasView, drawing: PKDrawing) {
        target.frame = bounds
        target.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        target.backgroundColor = .clear
        target.isOpaque = false
        target.isScrollEnabled = false
        target.bounces = false
        target.bouncesZoom = false
        target.alwaysBounceVertical = false
        target.alwaysBounceHorizontal = false
        target.contentInsetAdjustmentBehavior = .never
        target.delaysContentTouches = false
        target.canCancelContentTouches = false
        target.contentSize = bounds.size
        target.overrideUserInterfaceStyle = isDarkPaper ? .dark : .light
        target.drawingPolicy = allowsFingerDrawingSetting ? .anyInput : .pencilOnly
        target.isRulerActive = isRulerActiveSetting
        let usePKCanvas = isDrawModeActive && dockState.selectedSlot.kind.isPencilKitTool && (dockState.selectedSlot.kind != .lasso)
        target.isUserInteractionEnabled = usePKCanvas
        if dockState.selectedSlot.kind.isPencilKitTool && dockState.selectedSlot.kind != .lasso {
            target.tool = makePKTool(from: dockState.selectedSlot)
        }
        target.drawing = drawing
        target.clearUndoHistory()
        target.delegate = self
    }

    private func rebuildPKCanvasView(with drawing: PKDrawing) {
        let oldCanvas = canvasView
        let newCanvas = IsolatedPKCanvasView(frame: bounds)
        configurePKCanvasProperties(on: newCanvas, drawing: drawing)

        strokeTracker.resetTracking()
        oldCanvas.removeGestureRecognizer(strokeTracker)
        oldCanvas.delegate = nil
        newCanvas.addGestureRecognizer(strokeTracker)

        if oldCanvas.superview === self {
            insertSubview(newCanvas, aboveSubview: oldCanvas)
            oldCanvas.removeFromSuperview()
        } else if customInkOverlay.superview === self {
            insertSubview(newCanvas, belowSubview: customInkOverlay)
        } else if annotationLayer.superview === self {
            insertSubview(newCanvas, aboveSubview: annotationLayer)
        } else {
            addSubview(newCanvas)
        }

        lastAppliedPKSlot = dockState.selectedSlot.kind.isPencilKitTool && dockState.selectedSlot.kind != .lasso
            ? dockState.selectedSlot
            : nil
        canvasView = newCanvas
        newCanvas.layoutIfNeeded()
        onCanvasViewReplaced?(oldCanvas, newCanvas)
    }

    func reloadDrawingFromDisk() {
        isRestoringSnapshot = true
        let loaded = store.loadDrawing(for: page, in: noteID)
        if canvasView.drawing.dataRepresentation() != loaded.dataRepresentation() {
            rebuildPKCanvasView(with: loaded)
        }
        lastDrawingSnapshot = loaded
        lastCommittedSnapshot = currentSnapshot()
        isRestoringSnapshot = false
    }

    func applyToolDockState(_ state: ToolDockState) {
        let exitedSystemPicker = self.dockState.useSystemToolPicker && !state.useSystemToolPicker
        let slotChanged = exitedSystemPicker || (lastAppliedPKSlot != state.selectedSlot)
        self.dockState = state
        customInkOverlay.activeSlot = state.selectedSlot
        customInkOverlay.autoShapeEnabled = state.autoShapeEnabled
        customInkOverlay.vanishDuration = state.vanishDuration
        strokeTracker.isEraserMode = state.selectedSlot.kind.isEraser

        let useLasso = isDrawModeActive && (state.selectedSlot.kind == .lasso)
        lassoOverlay.isActive = useLasso
        lassoOverlay.rectSelectionMode = state.lassoRectMode
        lassoOverlay.includesAnnotations = state.lassoIncludesAnnotations
        let usePKCanvas = isDrawModeActive && state.selectedSlot.kind.isPencilKitTool && (state.selectedSlot.kind != .lasso)
        if canvasView.isUserInteractionEnabled != usePKCanvas {
            canvasView.isUserInteractionEnabled = usePKCanvas
        }

        if state.selectedSlot.kind.isPencilKitTool && state.selectedSlot.kind != .lasso && slotChanged {
            canvasView.tool = makePKTool(from: state.selectedSlot)
            lastAppliedPKSlot = state.selectedSlot
        }
    }

    private func makePKTool(from slot: DockToolSlot) -> PKTool {
        let color = UIColor(hex: slot.colorHex).withAlphaComponent(slot.opacity)
        switch slot.kind {
        case .pen:
            return PKInkingTool(.pen, color: color, width: slot.width)
        case .monoline:
            return PKInkingTool(.monoline, color: color, width: slot.width)
        case .fountainPen:
            return PKInkingTool(.fountainPen, color: color, width: slot.width)
        case .pencil:
            return PKInkingTool(.pencil, color: color, width: slot.width)
        case .watercolor:
            return PKInkingTool(.watercolor, color: color, width: slot.width)
        case .crayon:
            return PKInkingTool(.crayon, color: color, width: slot.width)
        case .highlighter:
            return PKInkingTool(.marker, color: color, width: slot.width)
        case .vectorEraser:
            return PKEraserTool(.vector, width: max(4, min(44, slot.width)))
        case .pixelEraser:
            return PKEraserTool(.bitmap, width: max(4, min(44, slot.width)))
        case .lasso:
            return PKLassoTool()
        default:
            return PKInkingTool(.pen, color: color, width: slot.width)
        }
    }

    func setAllowsFingerDrawing(_ allowed: Bool) {
        allowsFingerDrawingSetting = allowed
        let policy: PKCanvasViewDrawingPolicy = allowed ? .anyInput : .pencilOnly
        if canvasView.drawingPolicy != policy {
            canvasView.drawingPolicy = policy
        }
        strokeTracker.allowsFingerInput = allowed
        customInkOverlay.allowsFingerDrawing = allowed
    }

    func setRulerActive(_ active: Bool) {
        isRulerActiveSetting = active
        if canvasView.isRulerActive != active {
            canvasView.isRulerActive = active
        }
    }

    func addImageAnnotation(filename: String, imageSize: CGSize) {
        let maxW: CGFloat = min(bounds.width * 0.62, max(120, imageSize.width))
        let aspect = max(0.2, imageSize.height / max(1, imageSize.width))
        let targetH = min(bounds.height * 0.62, maxW * aspect)
        let model = ImageAnnotation(
            filename: filename,
            x: (bounds.width - maxW) * 0.5,
            y: (bounds.height - targetH) * 0.35,
            width: maxW,
            height: targetH
        )
        let previous = lastCommittedSnapshot
        page.images.append(model)
        pushUndoSnapshot(previous)
        rebuildAnnotations()
        selectAnnotation(model.id)
        onAnnotationsChanged?(page)
    }

    func addTextBoxAtCenter(stickyFillHex: String? = nil) {
        let width: CGFloat = min(stickyFillHex == nil ? 260 : 210, bounds.width - 40)
        let height: CGFloat = stickyFillHex == nil ? 84 : 140
        let model = TextBoxAnnotation(
            text: "",
            x: (bounds.width - width) * 0.5,
            y: bounds.height * 0.25,
            width: width,
            height: height,
            fontSize: 17,
            colorHex: "#1C1C1E",
            isBold: false,
            backgroundHex: stickyFillHex
        )
        let previous = lastCommittedSnapshot
        page.textBoxes.append(model)
        pushUndoSnapshot(previous)
        rebuildAnnotations()
        selectAnnotation(model.id)
        textBoxViews[model.id]?.beginEditing()
        onAnnotationsChanged?(page)
    }

    func addStampAnnotation(kind: StampKind, colorHex: String) {
        let sz = kind.defaultSize
        let model = StampAnnotation(
            kind: kind,
            x: max(20, (bounds.width - sz.width) * 0.5),
            y: max(40, (bounds.height - sz.height) * 0.32),
            colorHex: colorHex
        )
        let previous = lastCommittedSnapshot
        page.stamps.append(model)
        pushUndoSnapshot(previous)
        rebuildAnnotations()
        selectAnnotation(model.id)
        onAnnotationsChanged?(page)
    }

    func setAllRevealers(revealed: Bool) {
        guard !page.revealers.isEmpty else { return }
        let previous = lastCommittedSnapshot
        for idx in page.revealers.indices {
            page.revealers[idx].isRevealed = revealed
        }
        customInkOverlay.revealers = page.revealers
        pushUndoSnapshot(previous)
        onAnnotationsChanged?(page)
    }

    func clearAllRevealers() {
        guard !page.revealers.isEmpty else { return }
        let previous = lastCommittedSnapshot
        page.revealers = []
        customInkOverlay.revealers = []
        pushUndoSnapshot(previous)
        onAnnotationsChanged?(page)
    }

    func clearAllContent() {
        let previous = lastCommittedSnapshot
        isRestoringSnapshot = true
        rebuildPKCanvasView(with: PKDrawing())
        lastDrawingSnapshot = PKDrawing()
        isRestoringSnapshot = false

        page.customStrokes = []
        page.revealers = []
        page.textBoxes = []
        page.images = []
        page.stamps = []
        customInkOverlay.customStrokes = []
        customInkOverlay.revealers = []
        selectedAnnotationID = nil
        rebuildAnnotations()

        pushUndoSnapshot(previous)
        onDrawingChanged?(canvasView.drawing)
        onAnnotationsChanged?(page)
    }

    func rebuildAnnotations() {
        textBoxViews.values.forEach { $0.removeFromSuperview() }
        imageViews.values.forEach { $0.removeFromSuperview() }
        stampViews.values.forEach { $0.removeFromSuperview() }
        textBoxViews.removeAll()
        imageViews.removeAll()
        stampViews.removeAll()

        for imgModel in page.images {
            let url = store.imageURL(filename: imgModel.filename, in: noteID)
            let uiImage = UIImage(contentsOfFile: url.path)
            let imgView = AnnotationImageView(model: imgModel, image: uiImage)
            imgView.isSelected = (imgModel.id == selectedAnnotationID)

            imgView.onSelect = { [weak self] id in
                self?.onDidBecomeActive?()
                self?.selectAnnotation(id)
            }
            imgView.onCommitChange = { [weak self] updated, before in
                guard let self else { return }
                var previous = self.lastCommittedSnapshot
                if let idx = previous.images.firstIndex(where: { $0.id == before.id }) {
                    previous.images[idx] = before
                }
                if let idx = self.page.images.firstIndex(where: { $0.id == updated.id }) {
                    self.page.images[idx] = updated
                    self.pushUndoSnapshot(previous)
                    self.onAnnotationsChanged?(self.page)
                }
            }
            imgView.onDelete = { [weak self] id in
                guard let self else { return }
                let previous = self.lastCommittedSnapshot
                self.page.images.removeAll { $0.id == id }
                self.pushUndoSnapshot(previous)
                self.rebuildAnnotations()
                self.onAnnotationsChanged?(self.page)
            }
            annotationLayer.addSubview(imgView)
            imageViews[imgModel.id] = imgView
        }

        for stampModel in page.stamps {
            let stampView = AnnotationStampView(model: stampModel)
            stampView.onDarkPaper = isDarkPaper
            stampView.isSelected = (stampModel.id == selectedAnnotationID)

            stampView.onSelect = { [weak self] id in
                self?.onDidBecomeActive?()
                self?.selectAnnotation(id)
            }
            stampView.onCommitChange = { [weak self] updated, before in
                guard let self else { return }
                var previous = self.lastCommittedSnapshot
                if let idx = previous.stamps.firstIndex(where: { $0.id == before.id }) {
                    previous.stamps[idx] = before
                }
                if let idx = self.page.stamps.firstIndex(where: { $0.id == updated.id }) {
                    self.page.stamps[idx] = updated
                    self.pushUndoSnapshot(previous)
                    self.onAnnotationsChanged?(self.page)
                }
            }
            stampView.onDelete = { [weak self] id in
                guard let self else { return }
                let previous = self.lastCommittedSnapshot
                self.page.stamps.removeAll { $0.id == id }
                self.pushUndoSnapshot(previous)
                self.rebuildAnnotations()
                self.onAnnotationsChanged?(self.page)
            }
            annotationLayer.addSubview(stampView)
            stampViews[stampModel.id] = stampView
        }

        for txtModel in page.textBoxes {
            let txtView = AnnotationTextBoxView(model: txtModel)
            txtView.onDarkPaper = isDarkPaper
            txtView.isSelected = (txtModel.id == selectedAnnotationID)

            txtView.onSelect = { [weak self] id in
                self?.onDidBecomeActive?()
                self?.selectAnnotation(id)
            }
            txtView.onCommitChange = { [weak self] updated, before in
                guard let self else { return }
                var previous = self.lastCommittedSnapshot
                if let idx = previous.textBoxes.firstIndex(where: { $0.id == before.id }) {
                    previous.textBoxes[idx] = before
                }
                if let idx = self.page.textBoxes.firstIndex(where: { $0.id == updated.id }) {
                    self.page.textBoxes[idx] = updated
                    self.pushUndoSnapshot(previous)
                    self.onAnnotationsChanged?(self.page)
                }
            }
            txtView.onDelete = { [weak self] id in
                guard let self else { return }
                let previous = self.lastCommittedSnapshot
                self.page.textBoxes.removeAll { $0.id == id }
                self.pushUndoSnapshot(previous)
                self.rebuildAnnotations()
                self.onAnnotationsChanged?(self.page)
            }
            annotationLayer.addSubview(txtView)
            textBoxViews[txtModel.id] = txtView
        }
    }

    private func selectAnnotation(_ id: UUID?) {
        let wasAlreadyNil = (selectedAnnotationID == nil && id == nil)
        selectedAnnotationID = id
        for (key, view) in imageViews { view.isSelected = (key == id) }
        for (key, view) in stampViews { view.isSelected = (key == id) }
        for (key, view) in textBoxViews { view.isSelected = (key == id) }

        if let id {
            if let txt = page.textBoxes.first(where: { $0.id == id }) {
                onSelectionChanged?(SelectedAnnotationInfo(
                    id: id,
                    title: txt.backgroundHex != nil ? "Sticky Note" : "Text Box",
                    supportsColor: true,
                    colorHex: txt.colorHex,
                    isTextBox: true
                ))
                return
            }
            if let st = page.stamps.first(where: { $0.id == id }) {
                onSelectionChanged?(SelectedAnnotationInfo(
                    id: id,
                    title: st.kind.displayName,
                    supportsColor: true,
                    colorHex: st.colorHex,
                    isTextBox: false
                ))
                return
            }
            if page.images.contains(where: { $0.id == id }) {
                onSelectionChanged?(SelectedAnnotationInfo(
                    id: id,
                    title: "Image",
                    supportsColor: false,
                    colorHex: nil,
                    isTextBox: false
                ))
                return
            }
        }
        if !wasAlreadyNil {
            onSelectionChanged?(nil)
        }
    }

    func clearSelection() {
        endEditing(true)
        selectAnnotation(nil)
    }

    func editSelectedTextBox() {
        guard let id = selectedAnnotationID, let tv = textBoxViews[id] else { return }
        tv.beginEditing()
    }

    func deleteSelectedAnnotation() {
        guard let id = selectedAnnotationID else { return }
        let previous = lastCommittedSnapshot
        page.images.removeAll { $0.id == id }
        page.stamps.removeAll { $0.id == id }
        page.textBoxes.removeAll { $0.id == id }
        selectedAnnotationID = nil
        pushUndoSnapshot(previous)
        rebuildAnnotations()
        onAnnotationsChanged?(page)
        onSelectionChanged?(nil)
    }

    func duplicateSelectedAnnotation() {
        guard let id = selectedAnnotationID else { return }
        let previous = lastCommittedSnapshot
        var newID: UUID?
        if let src = page.textBoxes.first(where: { $0.id == id }) {
            let copy = TextBoxAnnotation(
                text: src.text,
                x: min(bounds.width - src.width, src.x + 24),
                y: min(bounds.height - src.height, src.y + 24),
                width: src.width,
                height: src.height,
                fontSize: src.fontSize,
                colorHex: src.colorHex,
                isBold: src.isBold,
                backgroundHex: src.backgroundHex
            )
            page.textBoxes.append(copy)
            newID = copy.id
        } else if let src = page.stamps.first(where: { $0.id == id }) {
            let copy = StampAnnotation(
                kind: src.kind,
                x: min(bounds.width - src.width, src.x + 24),
                y: min(bounds.height - src.height, src.y + 24),
                width: src.width,
                height: src.height,
                colorHex: src.colorHex,
                lineWidth: src.lineWidth
            )
            page.stamps.append(copy)
            newID = copy.id
        } else if let src = page.images.first(where: { $0.id == id }) {
            let copy = ImageAnnotation(
                filename: src.filename,
                x: min(bounds.width - src.width, src.x + 24),
                y: min(bounds.height - src.height, src.y + 24),
                width: src.width,
                height: src.height
            )
            page.images.append(copy)
            newID = copy.id
        }
        guard let newID else { return }
        pushUndoSnapshot(previous)
        rebuildAnnotations()
        selectAnnotation(newID)
        onAnnotationsChanged?(page)
    }

    func recolorSelectedAnnotation(hex: String) {
        guard let id = selectedAnnotationID else { return }
        let previous = lastCommittedSnapshot
        if let idx = page.stamps.firstIndex(where: { $0.id == id }) {
            page.stamps[idx].colorHex = hex
            pushUndoSnapshot(previous)
            rebuildAnnotations()
            selectAnnotation(id)
            onAnnotationsChanged?(page)
        } else if let idx = page.textBoxes.firstIndex(where: { $0.id == id }) {
            page.textBoxes[idx].colorHex = hex
            pushUndoSnapshot(previous)
            rebuildAnnotations()
            selectAnnotation(id)
            onAnnotationsChanged?(page)
        }
    }

    // MARK: - PKCanvasViewDelegate + Auto-Shape Snap + Undo Capture

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        onDidBecomeActive?()
        selectAnnotation(nil)
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !isRestoringSnapshot else { return }

        if isApplyingAutoShape {
            lastDrawingSnapshot = canvasView.drawing
            lastCommittedSnapshot = currentSnapshot()
            onDrawingChanged?(canvasView.drawing)
            return
        }

        let currentCount = canvasView.drawing.strokes.count
        let oldCount = lastDrawingSnapshot.strokes.count

        if dockState.autoShapeEnabled,
           strokeTracker.didHoldAtEnd,
           dockState.selectedSlot.kind.isInkingPen,
           currentCount == oldCount + 1,
           strokeTracker.trackedPoints.count >= 6,
           let recognized = ShapeSnapper.recognize(points: strokeTracker.trackedPoints),
           let lastStroke = canvasView.drawing.strokes.last {
            strokeTracker.trackedPoints.removeAll()
            let snappedStroke = ShapeSnapper.makePKStroke(
                for: recognized,
                using: lastStroke.ink,
                width: max(2.0, dockState.selectedSlot.width)
            )
            var strokes = canvasView.drawing.strokes
            strokes[strokes.count - 1] = snappedStroke

            let preStrokeSnapshot = lastCommittedSnapshot
            let snappedDrawing = PKDrawing(strokes: strokes)
            isApplyingAutoShape = true
            canvasView.drawing = snappedDrawing
            (canvasView as? IsolatedPKCanvasView)?.clearUndoHistory()
            isApplyingAutoShape = false

            lastDrawingSnapshot = canvasView.drawing
            pushUndoSnapshot(preStrokeSnapshot)
            onDrawingChanged?(canvasView.drawing)
            let snappedData = snappedDrawing.dataRepresentation()
            DispatchQueue.main.async { [weak self] in
                guard let self,
                      !self.strokeTracker.isTrackingTouch,
                      self.canvasView.drawing.dataRepresentation() == snappedData else { return }
                self.isRestoringSnapshot = true
                self.rebuildPKCanvasView(with: snappedDrawing)
                self.isRestoringSnapshot = false
            }
            return
        }

        let previous = lastCommittedSnapshot
        lastDrawingSnapshot = canvasView.drawing
        pushUndoSnapshot(previous)
        onDrawingChanged?(canvasView.drawing)

        if dockState.selectedSlot.kind.isEraser && currentCount < oldCount {
            if strokeTracker.isTrackingTouch {
                didErasePKDuringSwipe = true
            } else if dockState.returnToPenAfterEraser {
                onReturnToPenRequested?()
            }
        }
    }

    // MARK: - LassoOverlayHost & Clipboard Paste

    var currentDrawingForLasso: PKDrawing {
        get { canvasView.drawing }
        set {
            isRestoringSnapshot = true
            canvasView.drawing = newValue
            lastDrawingSnapshot = newValue
            isRestoringSnapshot = false
        }
    }

    var currentPageForLasso: NotePage {
        get { page }
        set { page = newValue }
    }

    var lassoPageBounds: CGRect { bounds }

    var isDarkPaperForLasso: Bool { isDarkPaper }

    func lassoDidBeginLiveTransform() -> PageSnapshot {
        onDidBecomeActive?()
        return lastCommittedSnapshot
    }

    func lassoDidUpdateLiveState(drawing: PKDrawing, page updatedPage: NotePage) {
        isRestoringSnapshot = true
        canvasView.drawing = drawing
        lastDrawingSnapshot = drawing
        isRestoringSnapshot = false

        let countsMatch =
            page.textBoxes.count == updatedPage.textBoxes.count &&
            page.stamps.count == updatedPage.stamps.count &&
            page.images.count == updatedPage.images.count

        page = updatedPage
        customInkOverlay.customStrokes = updatedPage.customStrokes
        customInkOverlay.revealers = updatedPage.revealers

        if countsMatch {
            for item in updatedPage.textBoxes {
                textBoxViews[item.id]?.syncLiveModel(item)
            }
            for item in updatedPage.stamps {
                stampViews[item.id]?.syncLiveModel(item)
            }
            for item in updatedPage.images {
                if let iv = imageViews[item.id] {
                    iv.model = item
                    iv.frame = item.frame
                }
            }
        } else {
            rebuildAnnotations()
        }
    }

    func lassoDidCommitTransform(previousSnapshot: PageSnapshot) {
        let currentDrawing = canvasView.drawing
        if currentDrawing.dataRepresentation() != previousSnapshot.drawingData {
            isRestoringSnapshot = true
            rebuildPKCanvasView(with: currentDrawing)
            lastDrawingSnapshot = currentDrawing
            isRestoringSnapshot = false
        }
        pushUndoSnapshot(previousSnapshot)
        onDrawingChanged?(canvasView.drawing)
        onAnnotationsChanged?(page)
    }

    func lassoNotifySelectionChanged(_ info: LassoSelectionInfo?) {
        onLassoSelectionChanged?(info)
    }

    func lassoRenderSnapshotImage(in rect: CGRect, clipPath: UIBezierPath?) -> UIImage? {
        let clampedRect = rect.intersection(bounds)
        guard !clampedRect.isEmpty, clampedRect.width >= 2, clampedRect.height >= 2 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: clampedRect.size, format: format)

        let wasHidden = lassoOverlay.isHidden
        lassoOverlay.isHidden = true
        defer { lassoOverlay.isHidden = wasHidden }

        return renderer.image { ctx in
            let cg = ctx.cgContext
            if let clipPath {
                cg.saveGState()
                cg.translateBy(x: -clampedRect.origin.x, y: -clampedRect.origin.y)
                clipPath.addClip()
                cg.translateBy(x: clampedRect.origin.x, y: clampedRect.origin.y)
            }

            switch page.kind {
            case .note(let template, let theme):
                cg.saveGState()
                cg.translateBy(x: -clampedRect.origin.x, y: -clampedRect.origin.y)
                PaperTemplateRenderer.draw(template: template, theme: theme, in: bounds, context: cg)
                cg.restoreGState()
            case .pdf(let filename, let pageIndex):
                UIColor.white.setFill()
                cg.fill(CGRect(origin: .zero, size: clampedRect.size))
                if let doc = store.pdfDocument(for: filename, in: noteID),
                   let pdfPage = doc.page(at: pageIndex) {
                    cg.saveGState()
                    cg.translateBy(x: -clampedRect.origin.x, y: -clampedRect.origin.y)
                    let baseRect = CGRect(origin: .zero, size: page.baseContentSize)
                    PDFPageRenderer.draw(pdfPage: pdfPage, in: baseRect, context: cg, darkFilter: page.pdfDarkFilter)
                    if page.rightNoteMargin > 0 {
                        let marginRect = CGRect(x: page.width, y: 0, width: page.rightNoteMargin, height: page.height)
                        PaperTemplateRenderer.drawRightNoteMargin(in: marginRect, context: cg)
                    }
                    cg.restoreGState()
                }
            }

            cg.saveGState()
            cg.translateBy(x: -clampedRect.origin.x, y: -clampedRect.origin.y)
            annotationLayer.layer.render(in: cg)
            cg.restoreGState()

            let pkImg = canvasView.drawing.image(from: clampedRect, scale: 2.0)
            pkImg.draw(in: CGRect(origin: .zero, size: clampedRect.size))

            cg.saveGState()
            cg.translateBy(x: -clampedRect.origin.x, y: -clampedRect.origin.y)
            customInkOverlay.layer.render(in: cg)
            cg.restoreGState()

            if clipPath != nil {
                cg.restoreGState()
            }
        }
    }

    func pasteFromClipboard() {
        guard let payload = CanvasClipboard.shared.payload else { return }
        onDidBecomeActive?()
        let previous = lastCommittedSnapshot

        var dx: CGFloat = 24
        var dy: CGFloat = 24
        let sourceRect = payload.boundingRect
        if !sourceRect.isEmpty {
            let safeBounds = bounds.insetBy(dx: 18, dy: 18)
            var targetOrigin = CGPoint(x: sourceRect.origin.x + 24, y: sourceRect.origin.y + 24)
            if !safeBounds.contains(targetOrigin) {
                targetOrigin.x = max(safeBounds.minX, min(safeBounds.maxX - min(sourceRect.width, safeBounds.width), (bounds.width - sourceRect.width) * 0.5))
                targetOrigin.y = max(safeBounds.minY, min(safeBounds.maxY - min(sourceRect.height, safeBounds.height), (bounds.height - sourceRect.height) * 0.35))
            }
            dx = targetOrigin.x - sourceRect.origin.x
            dy = targetOrigin.y - sourceRect.origin.y
        }

        if !payload.pkStrokes.isEmpty {
            let shifted = PKDrawing(strokes: payload.pkStrokes).transformed(using: CGAffineTransform(translationX: dx, y: dy))
            let merged = PKDrawing(strokes: canvasView.drawing.strokes + shifted.strokes)
            isRestoringSnapshot = true
            rebuildPKCanvasView(with: merged)
            lastDrawingSnapshot = canvasView.drawing
            isRestoringSnapshot = false
        }

        for stroke in payload.customStrokes {
            var copy = stroke
            copy.id = UUID()
            copy.points = stroke.points.map { CodablePoint(x: $0.x + dx, y: $0.y + dy) }
            page.customStrokes.append(copy)
        }
        for box in payload.textBoxes {
            var copy = box
            copy.id = UUID()
            copy.x += dx
            copy.y += dy
            page.textBoxes.append(copy)
        }
        for stamp in payload.stamps {
            var copy = stamp
            copy.id = UUID()
            copy.x += dx
            copy.y += dy
            page.stamps.append(copy)
        }
        for img in payload.images {
            var copy = img
            copy.id = UUID()
            copy.x += dx
            copy.y += dy
            page.images.append(copy)
        }
        for rev in payload.revealers {
            var copy = rev
            copy.id = UUID()
            copy.x += dx
            copy.y += dy
            page.revealers.append(copy)
        }

        customInkOverlay.customStrokes = page.customStrokes
        customInkOverlay.revealers = page.revealers
        rebuildAnnotations()
        pushUndoSnapshot(previous)
        onDrawingChanged?(canvasView.drawing)
        onAnnotationsChanged?(page)
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
