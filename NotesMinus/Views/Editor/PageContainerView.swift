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

    init(
        drawing: PKDrawing,
        customStrokes: [CustomStrokeAnnotation],
        revealers: [RevealerAnnotation],
        textBoxes: [TextBoxAnnotation],
        images: [ImageAnnotation]
    ) {
        self.drawingData = drawing.dataRepresentation()
        self.customStrokes = customStrokes
        self.revealers = revealers
        self.textBoxes = textBoxes
        self.images = images
    }
}

// MARK: - Paper Template Background View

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

// MARK: - Crisp Tiled PDF Background View

final class TiledPDFPageUIView: UIView {
    private let pdfPage: PDFPage

    override class var layerClass: AnyClass {
        CATiledLayer.self
    }

    init(frame: CGRect, pdfPage: PDFPage) {
        self.pdfPage = pdfPage
        super.init(frame: frame)
        backgroundColor = .white
        if let tiledLayer = layer as? CATiledLayer {
            tiledLayer.levelsOfDetail = 4
            tiledLayer.levelsOfDetailBias = 3
            tiledLayer.tileSize = CGSize(width: 512, height: 512)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext() else { return }
        cg.setFillColor(UIColor.white.cgColor)
        cg.fill(rect)
        PDFPageRenderer.draw(pdfPage: pdfPage, in: bounds, context: cg)
    }
}

// MARK: - Passive Stroke Tracker (for Auto-Shape snapping over PKCanvasView)

final class PassiveStrokeTrackerRecognizer: UIGestureRecognizer {
    var trackedPoints: [CGPoint] = []
    var allowsFingerInput: Bool = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard (event.allTouches?.count ?? touches.count) == 1,
              let touch = touches.first else {
            trackedPoints.removeAll()
            state = .failed
            return
        }
        if !allowsFingerInput && touch.type != .pencil {
            trackedPoints.removeAll()
            state = .failed
            return
        }
        trackedPoints = [touch.location(in: view)]
        state = .possible
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard (event.allTouches?.count ?? touches.count) == 1,
              let touch = touches.first else {
            trackedPoints.removeAll()
            state = .failed
            return
        }
        let coalesced = event.coalescedTouches(for: touch) ?? [touch]
        for item in coalesced {
            trackedPoints.append(item.location(in: view))
        }
        state = .possible
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first {
            trackedPoints.append(touch.location(in: view))
        }
        state = .failed // Never block PKCanvasView's own touches
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        trackedPoints.removeAll()
        state = .failed
    }
}

// MARK: - Vector Overlay (Custom Line Pens, Vanish Laser & Revealers)

final class CustomInkOverlayView: UIView {
    var customStrokes: [CustomStrokeAnnotation] = [] { didSet { setNeedsDisplay() } }
    var revealers: [RevealerAnnotation] = [] { didSet { setNeedsDisplay() } }

    var activeSlot: DockToolSlot = DockToolSlot.defaultSlots()[0]
    var autoShapeEnabled: Bool = true
    var vanishDuration: Double = 2.0
    var allowsFingerDrawing: Bool = false

    var onCustomStrokesChanged: (([CustomStrokeAnnotation]) -> Void)?
    var onRevealersChanged: (([RevealerAnnotation]) -> Void)?

    private var activePoints: [CGPoint] = []
    private var activeTouch: UITouch?
    private var laserPoints: [CGPoint] = []
    private var laserFadeTimer: Timer?
    private var laserOpacity: CGFloat = 1.0

    private var revealerOrigin: CGPoint?
    private var revealerCurrent: CGPoint?
    private var hasMutatedThisEraserGesture = false

    private lazy var longPressRecognizer: UILongPressGestureRecognizer = {
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        lp.minimumPressDuration = 0.55
        return lp
    }()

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

    var shouldInterceptTouches: Bool {
        !activeSlot.kind.isPencilKitTool || activeSlot.kind.isEraser
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        // Intercept when using custom ink tools or vanish laser
        if !activeSlot.kind.isPencilKitTool {
            if activeSlot.kind == .revealer {
                return true
            }
            return true
        }
        // When an eraser is selected and touches hit a custom stroke or revealer, allow erasing it
        if activeSlot.kind.isEraser {
            if customStrokeIndex(near: point, tolerance: max(18, activeSlot.width)) != nil {
                return true
            }
            if revealerIndex(at: point) != nil {
                return true
            }
        }
        // Let taps toggle an existing revealer when non-PK custom tools are inactive unless drawing
        if activeSlot.kind == .lasso, revealerIndex(at: point) != nil {
            return true
        }
        return false
    }

    private func isValidTouch(_ touch: UITouch, event: UIEvent?) -> Bool {
        if (event?.allTouches?.count ?? 1) > 1 {
            return false
        }
        if !allowsFingerDrawing && touch.type != .pencil && activeSlot.kind != .revealer && !activeSlot.kind.isEraser {
            return false
        }
        return true
    }

    private func cancelActiveGesture() {
        activeTouch = nil
        activePoints.removeAll()
        revealerOrigin = nil
        revealerCurrent = nil
        hasMutatedThisEraserGesture = false
        setNeedsDisplay()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard (event?.allTouches?.count ?? touches.count) == 1,
              let touch = touches.first,
              isValidTouch(touch, event: event) else {
            cancelActiveGesture()
            return
        }
        activeTouch = touch
        let loc = touch.location(in: self)

        if activeSlot.kind.isEraser {
            hasMutatedThisEraserGesture = eraseVectorOrRevealer(near: loc)
            return
        }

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
            setNeedsDisplay()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard (event?.allTouches?.count ?? touches.count) == 1,
              let activeTouch,
              touches.contains(activeTouch) else {
            cancelActiveGesture()
            return
        }
        let loc = activeTouch.location(in: self)

        if activeSlot.kind.isEraser {
            if eraseVectorOrRevealer(near: loc) {
                hasMutatedThisEraserGesture = true
            }
            return
        }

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
                if let last = activePoints.last, hypot(p.x - last.x, p.y - last.y) >= 1.5 {
                    activePoints.append(p)
                }
            }
            setNeedsDisplay()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let activeTouch, touches.contains(activeTouch) else {
            cancelActiveGesture()
            return
        }
        let loc = activeTouch.location(in: self)
        self.activeTouch = nil

        if activeSlot.kind.isEraser {
            hasMutatedThisEraserGesture = false
            return
        }

        if activeSlot.kind == .revealer, let origin = revealerOrigin {
            let rect = CGRect(
                x: min(origin.x, loc.x),
                y: min(origin.y, loc.y),
                width: abs(loc.x - origin.x),
                height: abs(loc.y - origin.y)
            )
            revealerOrigin = nil
            revealerCurrent = nil
            if rect.width >= 20 && rect.height >= 14 {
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
            if activePoints.count >= 2 {
                let committed = makeCommittedCustomStroke(style: style, rawPoints: activePoints)
                customStrokes.append(committed)
                onCustomStrokesChanged?(customStrokes)
            }
            activePoints.removeAll()
            setNeedsDisplay()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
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

    private func makeCommittedCustomStroke(style: CustomStrokeStyle, rawPoints: [CGPoint]) -> CustomStrokeAnnotation {
        if autoShapeEnabled, let snapped = ShapeSnapper.recognize(points: rawPoints) {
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

    @discardableResult
    private func eraseVectorOrRevealer(near point: CGPoint) -> Bool {
        let tolerance = max(16, activeSlot.width * 1.1)
        var didErase = false
        if let idx = customStrokeIndex(near: point, tolerance: tolerance) {
            customStrokes.remove(at: idx)
            onCustomStrokesChanged?(customStrokes)
            didErase = true
        } else if let rIdx = revealerIndex(at: point) {
            revealers.remove(at: rIdx)
            onRevealersChanged?(revealers)
            didErase = true
        }
        if didErase {
            setNeedsDisplay()
        }
        return didErase
    }

    private func revealerIndex(at point: CGPoint) -> Int? {
        revealers.lastIndex { $0.frame.insetBy(dx: -4, dy: -4).contains(point) }
    }

    private func customStrokeIndex(near point: CGPoint, tolerance: CGFloat) -> Int? {
        for (idx, stroke) in customStrokes.enumerated().reversed() {
            let pts = stroke.points.map(\.cgPoint)
            guard pts.count >= 2 else { continue }
            if stroke.shapeKind == .rectangle || stroke.shapeKind == .oval,
               let first = pts.first, let last = pts.last {
                let rect = CGRect(
                    x: min(first.x, last.x),
                    y: min(first.y, last.y),
                    width: abs(last.x - first.x),
                    height: abs(last.y - first.y)
                )
                let outer = rect.insetBy(dx: -tolerance, dy: -tolerance)
                let inner = rect.insetBy(dx: tolerance, dy: tolerance)
                if outer.contains(point) && (!inner.contains(point) || inner.isEmpty) {
                    return idx
                }
                continue
            }
            for i in 0..<(pts.count - 1) {
                if distanceFromPoint(point, toSegmentA: pts[i], b: pts[i + 1]) <= tolerance {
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
        let projX = a.x + t * dx
        let projY = a.y + t * dy
        return hypot(p.x - projX, p.y - projY)
    }

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext() else { return }

        for stroke in customStrokes {
            CustomStrokeRenderer.draw(stroke, in: cg)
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
            CustomStrokeRenderer.draw(preview, in: cg)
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
        let expansion: CGFloat = isSelected ? -20 : -6
        return bounds.insetBy(dx: expansion, dy: expansion).contains(point)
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

        resizeHandle.frame = CGRect(x: bounds.width - 14, y: bounds.height - 14, width: 24, height: 24)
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

// MARK: - Draggable & Resizable TextBox Annotation with Rich Formatting Accessory

final class AnnotationTextBoxView: UIView, UITextViewDelegate {
    var model: TextBoxAnnotation
    var onCommitChange: ((TextBoxAnnotation, _ beforeModel: TextBoxAnnotation) -> Void)?
    var onDelete: ((UUID) -> Void)?
    var onSelect: ((UUID) -> Void)?

    private let textView = UITextView()
    private let borderLayer = CAShapeLayer()
    private let dragHandle = UIView()
    private let resizeHandle = UIView()
    private let deleteButton = UIButton(type: .system)

    private var boldButton: UIButton?
    private var fillButton: UIButton?
    private var beforeEditModel: TextBoxAnnotation?
    private var beforeDragModel: TextBoxAnnotation?

    var isSelected: Bool = false {
        didSet { updateSelectionUI() }
    }

    private let paletteHexes = ["#1C1C1E", "#007AFF", "#FF3B30", "#34C759", "#FF9500", "#AF52DE"]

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
        let expansion: CGFloat = isSelected ? -20 : -6
        return bounds.insetBy(dx: expansion, dy: expansion).contains(point)
    }

    private func setupUI() {
        layer.cornerRadius = 8

        textView.frame = bounds.insetBy(dx: 4, dy: 4)
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.backgroundColor = .clear
        textView.text = model.text
        textView.delegate = self
        textView.isScrollEnabled = true
        textView.inputAccessoryView = makeAccessoryToolbar()
        addSubview(textView)

        borderLayer.strokeColor = UIColor.systemBlue.cgColor
        borderLayer.fillColor = UIColor.clear.cgColor
        borderLayer.lineWidth = 1.5
        borderLayer.lineDashPattern = [5, 3]
        layer.addSublayer(borderLayer)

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
        fillBtn.setImage(UIImage(systemName: "rectangle.fill"), for: .normal)
        fillBtn.frame = CGRect(x: 0, y: 0, width: 32, height: 32)
        fillBtn.layer.cornerRadius = 8
        fillBtn.addTarget(self, action: #selector(toggleCardBackground), for: .touchUpInside)
        fillBtn.widthAnchor.constraint(equalToConstant: 32).isActive = true
        fillBtn.heightAnchor.constraint(equalToConstant: 32).isActive = true
        self.fillButton = fillBtn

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
        textView.font = UIFont.systemFont(
            ofSize: model.fontSize,
            weight: model.isBold ? .bold : .regular
        )
        textView.textColor = UIColor(hex: model.colorHex)
        boldButton?.backgroundColor = model.isBold ? UIColor.systemBlue.withAlphaComponent(0.22) : UIColor.secondarySystemBackground
        fillButton?.tintColor = model.backgroundHex != nil ? .systemBlue : .secondaryLabel
        updateBackgroundAppearance()
    }

    private func updateBackgroundAppearance() {
        if let bgHex = model.backgroundHex, !bgHex.isEmpty {
            backgroundColor = UIColor(hex: bgHex).withAlphaComponent(0.92)
        } else {
            backgroundColor = isSelected ? UIColor.systemBackground.withAlphaComponent(0.86) : .clear
        }
    }

    private func setupGestures() {
        let dragPan = UIPanGestureRecognizer(target: self, action: #selector(handleDrag(_:)))
        dragHandle.addGestureRecognizer(dragPan)

        let resizePan = UIPanGestureRecognizer(target: self, action: #selector(handleResize(_:)))
        resizeHandle.addGestureRecognizer(resizePan)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        borderLayer.frame = bounds
        borderLayer.path = UIBezierPath(roundedRect: bounds, cornerRadius: 8).cgPath
        dragHandle.frame = CGRect(x: bounds.midX - 24, y: -14, width: 48, height: 18)
        resizeHandle.frame = CGRect(x: bounds.width - 12, y: bounds.height - 12, width: 24, height: 24)
    }

    private func updateSelectionUI() {
        borderLayer.isHidden = !isSelected
        dragHandle.isHidden = !isSelected
        resizeHandle.isHidden = !isSelected
        deleteButton.isHidden = !isSelected
        updateBackgroundAppearance()
    }

    func beginEditing() {
        onSelect?(model.id)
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

    @objc private func toggleCardBackground() {
        let before = model
        model.backgroundHex = (model.backgroundHex == nil) ? "#FFF9E6" : nil
        applyStyling()
        onCommitChange?(model, before)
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
        onSelect?(model.id)
    }

    func textViewDidChange(_ textView: UITextView) {
        model.text = textView.text
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        model.text = textView.text
        let before = beforeEditModel ?? model
        beforeEditModel = nil
        if before != model {
            onCommitChange?(model, before)
        }
    }
}

// MARK: - Complete Single Page Canvas Container

final class PageContainerView: UIView, PKCanvasViewDelegate, UIGestureRecognizerDelegate {
    private(set) var page: NotePage
    let noteID: UUID
    let store: LibraryStore

    private let backgroundContainer = UIView()
    let canvasView = PKCanvasView()
    private let customInkOverlay = CustomInkOverlayView()
    private let annotationLayer = UIView()
    private let strokeTracker = PassiveStrokeTrackerRecognizer()

    private var textBoxViews: [UUID: AnnotationTextBoxView] = [:]
    private var imageViews: [UUID: AnnotationImageView] = [:]
    private var selectedAnnotationID: UUID?

    private var dockState: ToolDockState
    private var isRestoringSnapshot = false
    private var isApplyingAutoShape = false
    private var lastDrawingSnapshot = PKDrawing()

    private var undoStack: [PageSnapshot] = []
    private var redoStack: [PageSnapshot] = []
    private var lastCommittedSnapshot: PageSnapshot
    private let maxUndoDepth = 40

    var isTextBoxCreationMode: Bool = false

    var onDrawingChanged: ((PKDrawing) -> Void)?
    var onAnnotationsChanged: ((NotePage) -> Void)?
    var onReturnToPenRequested: (() -> Void)?
    var onDidBecomeActive: (() -> Void)?
    var onSnapshotMutated: (() -> Void)?
    var onUndoStateChanged: (() -> Void)?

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
            images: page.images
        )

        super.init(frame: CGRect(origin: .zero, size: page.size))
        backgroundColor = .white
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 3)

        setupBackground()
        setupCanvas(initialDrawing: initialDrawing)
        setupCustomInkOverlay()
        setupAnnotationLayer()
        rebuildAnnotations()
        applyToolDockState(dockState)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func currentSnapshot() -> PageSnapshot {
        PageSnapshot(
            drawing: canvasView.drawing,
            customStrokes: page.customStrokes,
            revealers: page.revealers,
            textBoxes: page.textBoxes,
            images: page.images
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
        canvasView.drawing = restoredDrawing
        lastDrawingSnapshot = restoredDrawing

        page.customStrokes = snapshot.customStrokes
        page.revealers = snapshot.revealers
        page.textBoxes = snapshot.textBoxes
        page.images = snapshot.images

        customInkOverlay.customStrokes = page.customStrokes
        customInkOverlay.revealers = page.revealers
        selectedAnnotationID = nil
        rebuildAnnotations()

        lastCommittedSnapshot = snapshot
        isRestoringSnapshot = false

        onDrawingChanged?(restoredDrawing)
        onAnnotationsChanged?(page)
    }

    private func setupBackground() {
        backgroundContainer.frame = bounds
        backgroundContainer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backgroundContainer.clipsToBounds = true
        addSubview(backgroundContainer)

        switch page.kind {
        case .note(let template, let theme):
            let paperView = PaperTemplateUIView(frame: bounds)
            paperView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            paperView.template = template
            paperView.theme = theme
            backgroundContainer.addSubview(paperView)

        case .pdf(let pdfFilename, let pageIndex):
            if let pdfDoc = store.pdfDocument(for: pdfFilename, in: noteID),
               let pdfPage = pdfDoc.page(at: pageIndex) {
                let tiledView = TiledPDFPageUIView(frame: bounds, pdfPage: pdfPage)
                tiledView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                backgroundContainer.addSubview(tiledView)
            } else {
                let fallback = PaperTemplateUIView(frame: bounds)
                fallback.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                fallback.template = .blank
                fallback.theme = .white
                backgroundContainer.addSubview(fallback)
            }
        }
    }

    private func setupCanvas(initialDrawing: PKDrawing) {
        canvasView.frame = bounds
        canvasView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.delegate = self
        canvasView.drawingPolicy = .pencilOnly
        canvasView.drawing = initialDrawing
        lastDrawingSnapshot = initialDrawing

        strokeTracker.delegate = self
        canvasView.addGestureRecognizer(strokeTracker)
        addSubview(canvasView)
    }

    private func setupCustomInkOverlay() {
        customInkOverlay.frame = bounds
        customInkOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        customInkOverlay.customStrokes = page.customStrokes
        customInkOverlay.revealers = page.revealers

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

    @objc private func handleAnnotationLayerTap(_ recognizer: UITapGestureRecognizer) {
        onDidBecomeActive?()
        let location = recognizer.location(in: annotationLayer)

        for (_, view) in textBoxViews {
            if view.frame.insetBy(dx: -16, dy: -16).contains(location) { return }
        }
        for (_, view) in imageViews {
            if view.frame.insetBy(dx: -16, dy: -16).contains(location) { return }
        }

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
            isTextBoxCreationMode = false
        }
    }

    func syncPageMetadata(_ updated: NotePage) {
        let oldCustom = page.customStrokes
        let oldRevealers = page.revealers
        let oldText = page.textBoxes
        let oldImages = page.images
        self.page = updated
        if oldCustom != updated.customStrokes || oldRevealers != updated.revealers {
            customInkOverlay.customStrokes = updated.customStrokes
            customInkOverlay.revealers = updated.revealers
        }
        if oldText != updated.textBoxes || oldImages != updated.images {
            rebuildAnnotations()
        }
        lastCommittedSnapshot = currentSnapshot()
    }

    func reloadDrawingFromDisk() {
        isRestoringSnapshot = true
        let loaded = store.loadDrawing(for: page, in: noteID)
        canvasView.drawing = loaded
        lastDrawingSnapshot = loaded
        lastCommittedSnapshot = currentSnapshot()
        isRestoringSnapshot = false
    }

    func applyToolDockState(_ state: ToolDockState) {
        self.dockState = state
        customInkOverlay.activeSlot = state.selectedSlot
        customInkOverlay.autoShapeEnabled = state.autoShapeEnabled
        customInkOverlay.vanishDuration = state.vanishDuration

        if state.selectedSlot.kind.isPencilKitTool {
            canvasView.tool = makePKTool(from: state.selectedSlot)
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
            return PKEraserTool(.vector)
        case .pixelEraser:
            return PKEraserTool(.bitmap)
        case .lasso:
            return PKLassoTool()
        default:
            return PKInkingTool(.pen, color: color, width: slot.width)
        }
    }

    func setAllowsFingerDrawing(_ allowed: Bool) {
        canvasView.drawingPolicy = allowed ? .anyInput : .pencilOnly
        strokeTracker.allowsFingerInput = allowed
        customInkOverlay.allowsFingerDrawing = allowed
    }

    func setRulerActive(_ active: Bool) {
        canvasView.isRulerActive = active
    }

    func addImageAnnotation(filename: String, imageSize: CGSize) {
        let maxW: CGFloat = min(bounds.width * 0.65, max(120, imageSize.width))
        let aspect = max(0.2, imageSize.height / max(1, imageSize.width))
        let targetH = min(bounds.height * 0.65, maxW * aspect)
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

    func addTextBoxAtCenter() {
        let width: CGFloat = min(260, bounds.width - 40)
        let model = TextBoxAnnotation(
            text: "",
            x: (bounds.width - width) * 0.5,
            y: bounds.height * 0.28,
            width: width,
            height: 84
        )
        let previous = lastCommittedSnapshot
        page.textBoxes.append(model)
        pushUndoSnapshot(previous)
        rebuildAnnotations()
        selectAnnotation(model.id)
        textBoxViews[model.id]?.beginEditing()
        onAnnotationsChanged?(page)
    }

    func clearAllContent() {
        let previous = lastCommittedSnapshot
        isRestoringSnapshot = true
        canvasView.drawing = PKDrawing()
        lastDrawingSnapshot = PKDrawing()
        isRestoringSnapshot = false

        page.customStrokes = []
        page.revealers = []
        page.textBoxes = []
        page.images = []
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
        textBoxViews.removeAll()
        imageViews.removeAll()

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

        for txtModel in page.textBoxes {
            let txtView = AnnotationTextBoxView(model: txtModel)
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
        selectedAnnotationID = id
        for (key, view) in imageViews { view.isSelected = (key == id) }
        for (key, view) in textBoxViews { view.isSelected = (key == id) }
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
            isApplyingAutoShape = true
            canvasView.drawing = PKDrawing(strokes: strokes)
            isApplyingAutoShape = false

            lastDrawingSnapshot = canvasView.drawing
            pushUndoSnapshot(preStrokeSnapshot)
            onDrawingChanged?(canvasView.drawing)
            return
        }

        let previous = lastCommittedSnapshot
        lastDrawingSnapshot = canvasView.drawing
        pushUndoSnapshot(previous)
        onDrawingChanged?(canvasView.drawing)

        if dockState.returnToPenAfterEraser && dockState.selectedSlot.kind.isEraser && currentCount < oldCount {
            onReturnToPenRequested?()
        }
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
