import UIKit
import PDFKit
import PencilKit

// MARK: - Vector Paper Template View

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

// MARK: - Crisp Tiled PDF Page View

final class TiledPDFPageUIView: UIView {
    private var pdfPage: PDFPage?
    private let drawLock = NSLock()

    override class var layerClass: AnyClass {
        CATiledLayer.self
    }

    private var tiledLayer: CATiledLayer {
        // swiftlint:disable:next force_cast
        layer as! CATiledLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        isOpaque = true
        tiledLayer.levelsOfDetail = 4
        tiledLayer.levelsOfDetailBias = 3
        tiledLayer.tileSize = CGSize(width: 512, height: 512)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(pdfPage: PDFPage?) {
        self.pdfPage = pdfPage
        tiledLayer.contents = nil
        tiledLayer.setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext() else { return }
        cg.setFillColor(UIColor.white.cgColor)
        cg.fill(rect)

        guard let page = pdfPage else { return }
        drawLock.lock()
        defer { drawLock.unlock() }
        PDFPageRenderer.draw(pdfPage: page, in: bounds, context: cg)
    }
}

// MARK: - Passive Stroke Tracker for Auto-Shape Hold-to-Snap & Custom Eraser

final class PassiveStrokeTrackerRecognizer: UIGestureRecognizer {
    var allowsFingerInput: Bool = true
    var onStrokeMoved: (([CGPoint]) -> Void)?
    var onStrokeEnded: (([CGPoint]) -> Void)?
    var onHoldTriggered: (([CGPoint]) -> Void)?
    var onEraserDrag: ((CGPoint) -> Void)?

    private var points: [CGPoint] = []
    private var holdWorkItem: DispatchWorkItem?
    private var lastAnchorPoint: CGPoint = .zero
    private var holdFired = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        if !allowsFingerInput && touch.type != .pencil {
            state = .failed
            return
        }
        let pt = touch.location(in: view)
        points = [pt]
        lastAnchorPoint = pt
        holdFired = false
        scheduleHoldTimer()
        onEraserDrag?(pt)
        state = .possible
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { return }
        let pt = touch.location(in: view)
        points.append(pt)
        onStrokeMoved?(points)
        onEraserDrag?(pt)

        if hypot(pt.x - lastAnchorPoint.x, pt.y - lastAnchorPoint.y) > 8 {
            lastAnchorPoint = pt
            holdFired = false
            scheduleHoldTimer()
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        holdWorkItem?.cancel()
        holdWorkItem = nil
        onStrokeEnded?(points)
        points.removeAll()
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        holdWorkItem?.cancel()
        holdWorkItem = nil
        points.removeAll()
        state = .failed
    }

    private func scheduleHoldTimer() {
        holdWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.holdFired, self.points.count >= 4 else { return }
            self.holdFired = true
            self.onHoldTriggered?(self.points)
        }
        holdWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: item)
    }
}

// MARK: - Custom Vector Ink, Vanish Laser & Revealer Layer

final class CustomInkOverlayView: UIView {
    var customStrokes: [CustomStrokeAnnotation] = [] { didSet { setNeedsDisplay() } }
    var revealers: [RevealerAnnotation] = [] { didSet { setNeedsDisplay() } }

    var activeSlot: DockToolSlot = DockToolSlot(kind: .pen)
    var allowsFingerDrawing: Bool = true
    var autoShapeEnabled: Bool = true
    var vanishDuration: Double = 2.0

    var onCustomStrokeAdded: ((CustomStrokeAnnotation) -> Void)?
    var onRevealerAdded: ((RevealerAnnotation) -> Void)?
    var onRevealerToggled: ((UUID) -> Void)?
    var onRevealerDeleted: ((UUID) -> Void)?

    private var livePoints: [CGPoint] = []
    private var liveSnappedShape: RecognizedShape?
    private var liveRevealerStart: CGPoint?
    private var liveRevealerCurrent: CGPoint?
    private var holdWorkItem: DispatchWorkItem?
    private var lastAnchorPoint: CGPoint = .zero
    private var selectedRevealerID: UUID?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isMultipleTouchEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext() else { return }

        for stroke in customStrokes {
            CustomStrokeRenderer.draw(stroke, in: cg)
        }

        if let preview = makeLiveStrokeAnnotation() {
            CustomStrokeRenderer.draw(preview, in: cg)
        }

        for revealer in revealers {
            CustomStrokeRenderer.drawRevealer(revealer, in: cg, forExport: false)
            if revealer.id == selectedRevealerID {
                cg.saveGState()
                cg.setStrokeColor(UIColor.systemBlue.cgColor)
                cg.setLineWidth(2.0)
                cg.stroke(revealer.frame.insetBy(dx: -2, dy: -2))
                cg.restoreGState()
            }
        }

        if let start = liveRevealerStart, let end = liveRevealerCurrent {
            let previewRect = makeRevealerRect(from: start, to: end)
            let temp = RevealerAnnotation(
                x: previewRect.origin.x,
                y: previewRect.origin.y,
                width: previewRect.width,
                height: previewRect.height,
                colorHex: activeSlot.colorHex,
                isRevealed: false
            )
            CustomStrokeRenderer.drawRevealer(temp, in: cg, forExport: false)
        }
    }

    private func makeLiveStrokeAnnotation() -> CustomStrokeAnnotation? {
        guard let style = activeSlot.kind.customStrokeStyle, livePoints.count >= 2 else { return nil }
        if let snapped = liveSnappedShape {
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
            case .oval(let rect):
                return CustomStrokeAnnotation(
                    style: style,
                    shapeKind: .oval,
                    points: [CodablePoint(rect.origin), CodablePoint(CGPoint(x: rect.maxX, y: rect.maxY))],
                    colorHex: activeSlot.colorHex,
                    lineWidth: activeSlot.width,
                    opacity: activeSlot.opacity
                )
            case .rectangle(let rect):
                return CustomStrokeAnnotation(
                    style: style,
                    shapeKind: .rectangle,
                    points: [CodablePoint(rect.origin), CodablePoint(CGPoint(x: rect.maxX, y: rect.maxY))],
                    colorHex: activeSlot.colorHex,
                    lineWidth: activeSlot.width,
                    opacity: activeSlot.opacity
                )
            }
        }
        return CustomStrokeAnnotation(
            style: style,
            shapeKind: .polyline,
            points: livePoints.map(CodablePoint.init),
            colorHex: activeSlot.colorHex,
            lineWidth: activeSlot.width,
            opacity: activeSlot.opacity
        )
    }

    private func makeRevealerRect(from a: CGPoint, to b: CGPoint) -> CGRect {
        let rawW = abs(b.x - a.x)
        let rawH = abs(b.y - a.y)
        let height = max(26, rawH)
        let minY = rawH < 26 ? (min(a.y, b.y) - 13) : min(a.y, b.y)
        return CGRect(x: min(a.x, b.x), y: max(0, minY), width: max(32, rawW), height: height)
    }

    // MARK: - Touch Handling

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        if !allowsFingerDrawing && touch.type != .pencil { return }
        let pt = touch.location(in: self)

        if activeSlot.kind == .revealer {
            if let hit = revealers.last(where: { $0.frame.insetBy(dx: -6, dy: -6).contains(pt) }) {
                onRevealerToggled?(hit.id)
                return
            }
            liveRevealerStart = pt
            liveRevealerCurrent = pt
            setNeedsDisplay()
            return
        }

        if activeSlot.kind == .vanishLaser || activeSlot.kind.customStrokeStyle != nil {
            livePoints = [pt]
            liveSnappedShape = nil
            lastAnchorPoint = pt
            if activeSlot.kind.customStrokeStyle != nil {
                scheduleHoldTimer()
            }
            setNeedsDisplay()
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        if !allowsFingerDrawing && touch.type != .pencil { return }
        let pt = touch.location(in: self)

        if activeSlot.kind == .revealer, liveRevealerStart != nil {
            liveRevealerCurrent = pt
            setNeedsDisplay()
            return
        }

        guard !livePoints.isEmpty else { return }
        if let last = livePoints.last, hypot(pt.x - last.x, pt.y - last.y) >= 2.0 {
            livePoints.append(pt)
        }

        if activeSlot.kind.customStrokeStyle != nil,
           hypot(pt.x - lastAnchorPoint.x, pt.y - lastAnchorPoint.y) > 8 {
            lastAnchorPoint = pt
            liveSnappedShape = nil
            scheduleHoldTimer()
        }
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        holdWorkItem?.cancel()
        holdWorkItem = nil

        if activeSlot.kind == .revealer, let start = liveRevealerStart, let end = liveRevealerCurrent {
            let rect = makeRevealerRect(from: start, to: end)
            liveRevealerStart = nil
            liveRevealerCurrent = nil
            if rect.width >= 20 {
                let item = RevealerAnnotation(
                    x: rect.origin.x,
                    y: rect.origin.y,
                    width: rect.width,
                    height: rect.height,
                    colorHex: activeSlot.colorHex,
                    isRevealed: false
                )
                onRevealerAdded?(item)
            }
            setNeedsDisplay()
            return
        }

        if activeSlot.kind == .vanishLaser {
            let pts = livePoints
            livePoints.removeAll()
            setNeedsDisplay()
            emitVanishingLaser(points: pts)
            return
        }

        if let committed = makeLiveStrokeAnnotation() {
            let simplified = committed.shapeKind == .polyline
                ? CustomStrokeAnnotation(
                    style: committed.style,
                    shapeKind: .polyline,
                    points: downsample(livePoints, minDistance: 3.0).map(CodablePoint.init),
                    colorHex: committed.colorHex,
                    lineWidth: committed.lineWidth,
                    opacity: committed.opacity
                )
                : committed
            livePoints.removeAll()
            liveSnappedShape = nil
            setNeedsDisplay()
            if simplified.points.count >= 2 {
                onCustomStrokeAdded?(simplified)
            }
        } else {
            livePoints.removeAll()
            liveSnappedShape = nil
            setNeedsDisplay()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        holdWorkItem?.cancel()
        holdWorkItem = nil
        livePoints.removeAll()
        liveSnappedShape = nil
        liveRevealerStart = nil
        liveRevealerCurrent = nil
        setNeedsDisplay()
    }

    private func scheduleHoldTimer() {
        holdWorkItem?.cancel()
        guard autoShapeEnabled else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self, let recognized = ShapeSnapper.recognize(points: self.livePoints) else { return }
            self.liveSnappedShape = recognized
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            self.setNeedsDisplay()
        }
        holdWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42, execute: item)
    }

    private func downsample(_ pts: [CGPoint], minDistance: CGFloat) -> [CGPoint] {
        guard pts.count > 2 else { return pts }
        var out = [pts[0]]
        for p in pts.dropFirst().dropLast() {
            if let prev = out.last, hypot(p.x - prev.x, p.y - prev.y) >= minDistance {
                out.append(p)
            }
        }
        if let last = pts.last { out.append(last) }
        return out
    }

    private func emitVanishingLaser(points: [CGPoint]) {
        guard points.count >= 2 else { return }
        let path = UIBezierPath()
        path.move(to: points[0])
        for p in points.dropFirst() { path.addLine(to: p) }

        let shapeLayer = CAShapeLayer()
        shapeLayer.path = path.cgPath
        shapeLayer.fillColor = UIColor.clear.cgColor
        shapeLayer.strokeColor = UIColor(hex: activeSlot.colorHex).cgColor
        shapeLayer.lineWidth = max(3, activeSlot.width)
        shapeLayer.lineCap = .round
        shapeLayer.lineJoin = .round
        shapeLayer.shadowColor = UIColor(hex: activeSlot.colorHex).cgColor
        shapeLayer.shadowRadius = 6
        shapeLayer.shadowOpacity = 0.85
        shapeLayer.shadowOffset = .zero
        layer.addSublayer(shapeLayer)

        let anim = CABasicAnimation(keyPath: "opacity")
        anim.fromValue = 1.0
        anim.toValue = 0.0
        anim.duration = max(0.5, vanishDuration)
        anim.fillMode = .forwards
        anim.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setCompletionBlock {
            shapeLayer.removeFromSuperlayer()
        }
        shapeLayer.add(anim, forKey: "fadeOut")
        CATransaction.commit()
    }
}

// MARK: - Draggable / Resizable Image Annotation

final class AnnotationImageView: UIView {
    var annotation: ImageAnnotation
    var onUpdate: (ImageAnnotation) -> Void
    var onDelete: (UUID) -> Void
    var onSelect: (UUID) -> Void

    private let imageView = UIImageView()
    private let resizeHandle = UIView()
    private let deleteButton = UIButton(type: .system)

    var isSelected: Bool = false {
        didSet { updateSelectionUI() }
    }

    init(
        annotation: ImageAnnotation,
        image: UIImage?,
        onSelect: @escaping (UUID) -> Void,
        onUpdate: @escaping (ImageAnnotation) -> Void,
        onDelete: @escaping (UUID) -> Void
    ) {
        self.annotation = annotation
        self.onSelect = onSelect
        self.onUpdate = onUpdate
        self.onDelete = onDelete
        super.init(frame: annotation.frame)
        setup(image: image)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup(image: UIImage?) {
        clipsToBounds = false
        layer.borderColor = UIColor.systemBlue.cgColor

        imageView.frame = bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        imageView.contentMode = .scaleAspectFit
        imageView.image = image
        addSubview(imageView)

        resizeHandle.frame = CGRect(x: bounds.width - 22, y: bounds.height - 22, width: 22, height: 22)
        resizeHandle.autoresizingMask = [.flexibleLeftMargin, .flexibleTopMargin]
        resizeHandle.backgroundColor = .systemBlue
        resizeHandle.layer.cornerRadius = 11
        resizeHandle.layer.borderColor = UIColor.white.cgColor
        resizeHandle.layer.borderWidth = 2
        addSubview(resizeHandle)

        deleteButton.frame = CGRect(x: -10, y: -10, width: 24, height: 24)
        deleteButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        deleteButton.tintColor = .systemRed
        deleteButton.backgroundColor = .white
        deleteButton.layer.cornerRadius = 12
        deleteButton.addTarget(self, action: #selector(handleDelete), for: .touchUpInside)
        addSubview(deleteButton)

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleMove(_:)))
        addGestureRecognizer(pan)

        let resizePan = UIPanGestureRecognizer(target: self, action: #selector(handleResize(_:)))
        resizeHandle.addGestureRecognizer(resizePan)
        pan.require(toFail: resizePan)

        updateSelectionUI()
    }

    private func updateSelectionUI() {
        layer.borderWidth = isSelected ? 1.5 : 0
        resizeHandle.isHidden = !isSelected
        deleteButton.isHidden = !isSelected
    }

    @objc private func handleTap() {
        onSelect(annotation.id)
    }

    @objc private func handleDelete() {
        onDelete(annotation.id)
    }

    @objc private func handleMove(_ gesture: UIPanGestureRecognizer) {
        guard let superview else { return }
        onSelect(annotation.id)
        let delta = gesture.translation(in: superview)
        gesture.setTranslation(.zero, in: superview)

        var newFrame = frame.offsetBy(dx: delta.x, dy: delta.y)
        newFrame.origin.x = max(0, min(superview.bounds.width - newFrame.width, newFrame.origin.x))
        newFrame.origin.y = max(0, min(superview.bounds.height - newFrame.height, newFrame.origin.y))
        frame = newFrame

        if gesture.state == .ended || gesture.state == .cancelled {
            annotation.frame = frame
            onUpdate(annotation)
        }
    }

    @objc private func handleResize(_ gesture: UIPanGestureRecognizer) {
        guard let superview else { return }
        let delta = gesture.translation(in: superview)
        gesture.setTranslation(.zero, in: superview)

        let newW = max(60, min(superview.bounds.width - frame.origin.x, frame.width + delta.x))
        let newH = max(60, min(superview.bounds.height - frame.origin.y, frame.height + delta.y))
        frame.size = CGSize(width: newW, height: newH)

        if gesture.state == .ended || gesture.state == .cancelled {
            annotation.frame = frame
            onUpdate(annotation)
        }
    }
}

// MARK: - Draggable / Resizable Text Box Annotation

final class AnnotationTextBoxView: UIView, UITextViewDelegate {
    var annotation: TextBoxAnnotation
    var onUpdate: (TextBoxAnnotation) -> Void
    var onDelete: (UUID) -> Void
    var onSelect: (UUID) -> Void

    private let textView = UITextView()
    private let dragHandle = UIView()
    private let resizeHandle = UIView()
    private let deleteButton = UIButton(type: .system)

    var isSelected: Bool = false {
        didSet { updateSelectionUI() }
    }

    init(
        annotation: TextBoxAnnotation,
        onSelect: @escaping (UUID) -> Void,
        onUpdate: @escaping (TextBoxAnnotation) -> Void,
        onDelete: @escaping (UUID) -> Void
    ) {
        self.annotation = annotation
        self.onSelect = onSelect
        self.onUpdate = onUpdate
        self.onDelete = onDelete
        super.init(frame: annotation.frame)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func focusTextEditor() {
        isSelected = true
        textView.becomeFirstResponder()
    }

    private func setup() {
        clipsToBounds = false
        backgroundColor = .clear
        layer.borderColor = UIColor.systemBlue.cgColor
        layer.cornerRadius = 4

        textView.frame = bounds
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        textView.backgroundColor = .clear
        textView.text = annotation.text
        textView.font = UIFont.systemFont(ofSize: annotation.fontSize)
        textView.textColor = UIColor(hex: annotation.colorHex)
        textView.delegate = self
        textView.isScrollEnabled = true
        addSubview(textView)

        dragHandle.frame = CGRect(x: bounds.width / 2 - 22, y: -12, width: 44, height: 18)
        dragHandle.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin]
        dragHandle.backgroundColor = .systemBlue
        dragHandle.layer.cornerRadius = 9
        let gripLabel = UIImageView(image: UIImage(systemName: "line.3.horizontal"))
        gripLabel.tintColor = .white
        gripLabel.contentMode = .scaleAspectFit
        gripLabel.frame = dragHandle.bounds.insetBy(dx: 8, dy: 3)
        dragHandle.addSubview(gripLabel)
        addSubview(dragHandle)

        resizeHandle.frame = CGRect(x: bounds.width - 20, y: bounds.height - 20, width: 20, height: 20)
        resizeHandle.autoresizingMask = [.flexibleLeftMargin, .flexibleTopMargin]
        resizeHandle.backgroundColor = .systemBlue
        resizeHandle.layer.cornerRadius = 10
        resizeHandle.layer.borderColor = UIColor.white.cgColor
        resizeHandle.layer.borderWidth = 2
        addSubview(resizeHandle)

        deleteButton.frame = CGRect(x: -10, y: -10, width: 24, height: 24)
        deleteButton.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        deleteButton.tintColor = .systemRed
        deleteButton.backgroundColor = .white
        deleteButton.layer.cornerRadius = 12
        deleteButton.addTarget(self, action: #selector(handleDelete), for: .touchUpInside)
        addSubview(deleteButton)

        let movePan = UIPanGestureRecognizer(target: self, action: #selector(handleMove(_:)))
        dragHandle.addGestureRecognizer(movePan)

        let resizePan = UIPanGestureRecognizer(target: self, action: #selector(handleResize(_:)))
        resizeHandle.addGestureRecognizer(resizePan)

        updateSelectionUI()
    }

    private func updateSelectionUI() {
        layer.borderWidth = isSelected ? 1.5 : 0
        dragHandle.isHidden = !isSelected
        resizeHandle.isHidden = !isSelected
        deleteButton.isHidden = !isSelected
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        onSelect(annotation.id)
        if textView.text == "Tap to edit" {
            textView.text = ""
        }
    }

    func textViewDidChange(_ textView: UITextView) {
        annotation.text = textView.text
        onUpdate(annotation)
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        annotation.text = textView.text
        onUpdate(annotation)
    }

    @objc private func handleDelete() {
        onDelete(annotation.id)
    }

    @objc private func handleMove(_ gesture: UIPanGestureRecognizer) {
        guard let superview else { return }
        onSelect(annotation.id)
        let delta = gesture.translation(in: superview)
        gesture.setTranslation(.zero, in: superview)

        var newFrame = frame.offsetBy(dx: delta.x, dy: delta.y)
        newFrame.origin.x = max(0, min(superview.bounds.width - newFrame.width, newFrame.origin.x))
        newFrame.origin.y = max(14, min(superview.bounds.height - newFrame.height, newFrame.origin.y))
        frame = newFrame

        if gesture.state == .ended || gesture.state == .cancelled {
            annotation.frame = frame
            onUpdate(annotation)
        }
    }

    @objc private func handleResize(_ gesture: UIPanGestureRecognizer) {
        guard let superview else { return }
        let delta = gesture.translation(in: superview)
        gesture.setTranslation(.zero, in: superview)

        let newW = max(80, min(superview.bounds.width - frame.origin.x, frame.width + delta.x))
        let newH = max(44, min(superview.bounds.height - frame.origin.y, frame.height + delta.y))
        frame.size = CGSize(width: newW, height: newH)

        if gesture.state == .ended || gesture.state == .cancelled {
            annotation.frame = frame
            onUpdate(annotation)
        }
    }
}

// MARK: - Single Page Container (Background + Annotations + Custom Ink + PencilKit)

final class PageContainerView: UIView, PKCanvasViewDelegate, UIGestureRecognizerDelegate {
    private(set) var page: NotePage
    let canvasView = PKCanvasView()
    private let paperView = PaperTemplateUIView()
    private let pdfView = TiledPDFPageUIView()
    private let annotationsOverlay = UIView()
    private let customInkOverlay = CustomInkOverlayView()

    private var selectedAnnotationID: UUID?
    private var textBoxViews: [UUID: AnnotationTextBoxView] = [:]
    private var imageViews: [UUID: AnnotationImageView] = [:]

    var onDrawingChanged: ((NotePage, PKDrawing) -> Void)?
    var onPageActivated: ((NotePage) -> Void)?
    var onAnnotationsChanged: ((NotePage) -> Void)?
    var onEraserFinished: (() -> Void)?

    private var imageLoader: ((String) -> UIImage?)?
    private var currentToolMode: EditorToolMode = .draw
    private var currentDockState: ToolDockState = ToolDockState()
    private var passiveTracker: PassiveStrokeTrackerRecognizer?
    private var pendingAutoShape: RecognizedShape?
    private var isApplyingAutoShape = false

    init(
        page: NotePage,
        drawing: PKDrawing,
        pdfDocument: PDFDocument?,
        imageLoader: @escaping (String) -> UIImage?
    ) {
        self.page = page
        self.imageLoader = imageLoader
        super.init(frame: CGRect(origin: .zero, size: page.size))
        setupViews(drawing: drawing, pdfDocument: pdfDocument)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews(drawing: PKDrawing, pdfDocument: PDFDocument?) {
        backgroundColor = .white
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 3)

        paperView.frame = bounds
        paperView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(paperView)

        pdfView.frame = bounds
        pdfView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(pdfView)

        annotationsOverlay.frame = bounds
        annotationsOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        annotationsOverlay.backgroundColor = .clear
        addSubview(annotationsOverlay)

        let tapOverlay = UITapGestureRecognizer(target: self, action: #selector(handleOverlayTap(_:)))
        tapOverlay.cancelsTouchesInView = false
        annotationsOverlay.addGestureRecognizer(tapOverlay)

        customInkOverlay.frame = bounds
        customInkOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        customInkOverlay.onCustomStrokeAdded = { [weak self] stroke in
            guard let self else { return }
            self.page.customStrokes.append(stroke)
            self.customInkOverlay.customStrokes = self.page.customStrokes
            self.onPageActivated?(self.page)
            self.onAnnotationsChanged?(self.page)
        }
        customInkOverlay.onRevealerAdded = { [weak self] revealer in
            guard let self else { return }
            self.page.revealers.append(revealer)
            self.customInkOverlay.revealers = self.page.revealers
            self.onPageActivated?(self.page)
            self.onAnnotationsChanged?(self.page)
        }
        customInkOverlay.onRevealerToggled = { [weak self] id in
            guard let self, let idx = self.page.revealers.firstIndex(where: { $0.id == id }) else { return }
            self.page.revealers[idx].isRevealed.toggle()
            self.customInkOverlay.revealers = self.page.revealers
            self.onAnnotationsChanged?(self.page)
        }
        customInkOverlay.onRevealerDeleted = { [weak self] id in
            guard let self else { return }
            self.page.revealers.removeAll { $0.id == id }
            self.customInkOverlay.revealers = self.page.revealers
            self.onAnnotationsChanged?(self.page)
        }
        addSubview(customInkOverlay)

        canvasView.frame = bounds
        canvasView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.isScrollEnabled = false
        canvasView.drawing = drawing
        canvasView.delegate = self
        addSubview(canvasView)

        let tracker = PassiveStrokeTrackerRecognizer(target: nil, action: nil)
        tracker.cancelsTouchesInView = false
        tracker.delaysTouchesBegan = false
        tracker.delaysTouchesEnded = false
        tracker.delegate = self
        tracker.onHoldTriggered = { [weak self] pts in
            guard let self else { return }
            guard !self.currentDockState.useSystemToolPicker,
                  self.currentDockState.autoShapeEnabled,
                  self.currentDockState.selectedSlot.kind.isInkingPen,
                  let shape = ShapeSnapper.recognize(points: pts) else { return }
            self.pendingAutoShape = shape
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        tracker.onEraserDrag = { [weak self] pt in
            guard let self else { return }
            guard !self.currentDockState.useSystemToolPicker,
                  self.currentDockState.selectedSlot.kind.isEraser else { return }
            self.eraseCustomInkAndRevealers(at: pt)
        }
        canvasView.addGestureRecognizer(tracker)
        passiveTracker = tracker

        configureBackground(with: pdfDocument)
        rebuildAnnotationViews()
        syncCustomOverlayData()
    }

    func update(
        page: NotePage,
        pdfDocument: PDFDocument?,
        toolMode: EditorToolMode,
        allowsFingerDrawing: Bool,
        dockState: ToolDockState,
        isRulerActive: Bool
    ) {
        let needsRebuild = (self.page.textBoxes != page.textBoxes) || (self.page.images != page.images)
        let kindChanged = (self.page.kind != page.kind)
        self.page = page

        if kindChanged {
            configureBackground(with: pdfDocument)
        }
        if needsRebuild {
            rebuildAnnotationViews()
        }
        syncCustomOverlayData()
        applyToolState(
            toolMode: toolMode,
            allowsFingerDrawing: allowsFingerDrawing,
            dockState: dockState,
            isRulerActive: isRulerActive
        )
    }

    func applyToolState(
        toolMode: EditorToolMode,
        allowsFingerDrawing: Bool,
        dockState: ToolDockState,
        isRulerActive: Bool
    ) {
        currentToolMode = toolMode
        currentDockState = dockState
        passiveTracker?.allowsFingerInput = allowsFingerDrawing

        customInkOverlay.activeSlot = dockState.selectedSlot
        customInkOverlay.allowsFingerDrawing = allowsFingerDrawing
        customInkOverlay.autoShapeEnabled = dockState.autoShapeEnabled
        customInkOverlay.vanishDuration = dockState.vanishDuration

        canvasView.drawingPolicy = allowsFingerDrawing ? .anyInput : .pencilOnly
        canvasView.isRulerActive = (toolMode == .draw) && isRulerActive

        if !dockState.useSystemToolPicker {
            canvasView.tool = makePKTool(from: dockState.selectedSlot)
        }

        switch toolMode {
        case .draw:
            clearSelection()
            if dockState.useSystemToolPicker || dockState.selectedSlot.kind.isPencilKitTool {
                canvasView.isUserInteractionEnabled = true
                customInkOverlay.isUserInteractionEnabled = false
                annotationsOverlay.isUserInteractionEnabled = false
            } else {
                canvasView.isUserInteractionEnabled = false
                customInkOverlay.isUserInteractionEnabled = true
                annotationsOverlay.isUserInteractionEnabled = false
            }
        case .pan, .text:
            canvasView.isUserInteractionEnabled = false
            customInkOverlay.isUserInteractionEnabled = false
            annotationsOverlay.isUserInteractionEnabled = true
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
            return PKEraserTool(.vector, width: slot.width)
        case .pixelEraser:
            return PKEraserTool(.bitmap, width: slot.width)
        case .lasso:
            return PKLassoTool()
        default:
            return PKInkingTool(.pen, color: color, width: slot.width)
        }
    }

    private func syncCustomOverlayData() {
        if customInkOverlay.customStrokes != page.customStrokes {
            customInkOverlay.customStrokes = page.customStrokes
        }
        if customInkOverlay.revealers != page.revealers {
            customInkOverlay.revealers = page.revealers
        }
    }

    private func configureBackground(with pdfDocument: PDFDocument?) {
        switch page.kind {
        case .note(let template, let theme):
            paperView.isHidden = false
            pdfView.isHidden = true
            paperView.template = template
            paperView.theme = theme

        case .pdf(_, let pageIndex):
            paperView.isHidden = true
            pdfView.isHidden = false
            pdfView.configure(pdfPage: pdfDocument?.page(at: pageIndex))
        }
    }

    private func rebuildAnnotationViews() {
        annotationsOverlay.subviews.forEach { $0.removeFromSuperview() }
        textBoxViews.removeAll()
        imageViews.removeAll()

        for imgAnn in page.images {
            let uiImage = imageLoader?(imgAnn.filename)
            let view = AnnotationImageView(
                annotation: imgAnn,
                image: uiImage,
                onSelect: { [weak self] id in self?.selectAnnotation(id) },
                onUpdate: { [weak self] updated in self?.updateImage(updated) },
                onDelete: { [weak self] id in self?.deleteImage(id) }
            )
            view.isSelected = (selectedAnnotationID == imgAnn.id)
            annotationsOverlay.addSubview(view)
            imageViews[imgAnn.id] = view
        }

        for box in page.textBoxes {
            let view = AnnotationTextBoxView(
                annotation: box,
                onSelect: { [weak self] id in self?.selectAnnotation(id) },
                onUpdate: { [weak self] updated in self?.updateTextBox(updated) },
                onDelete: { [weak self] id in self?.deleteTextBox(id) }
            )
            view.isSelected = (selectedAnnotationID == box.id)
            annotationsOverlay.addSubview(view)
            textBoxViews[box.id] = view
        }
    }

    @objc private func handleOverlayTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: annotationsOverlay)
        for sub in annotationsOverlay.subviews where sub.frame.contains(point) {
            return
        }

        if currentToolMode == .pan,
           let hitIdx = page.revealers.lastIndex(where: { $0.frame.insetBy(dx: -6, dy: -6).contains(point) }) {
            page.revealers[hitIdx].isRevealed.toggle()
            customInkOverlay.revealers = page.revealers
            onAnnotationsChanged?(page)
            return
        }

        if currentToolMode == .text {
            let clampedX = min(max(16, point.x - 100), bounds.width - 256)
            let clampedY = min(max(20, point.y - 24), bounds.height - 96)
            let newBox = TextBoxAnnotation(
                text: "Tap to edit",
                x: clampedX,
                y: clampedY,
                width: 240,
                height: 80,
                fontSize: 18,
                colorHex: defaultTextHex()
            )
            page.textBoxes.append(newBox)
            selectedAnnotationID = newBox.id
            rebuildAnnotationViews()
            onAnnotationsChanged?(page)
            textBoxViews[newBox.id]?.focusTextEditor()
        } else {
            clearSelection()
            endEditing(true)
        }
    }

    private func eraseCustomInkAndRevealers(at point: CGPoint) {
        let hitRadius: CGFloat = max(16, currentDockState.selectedSlot.width)
        let beforeStrokeCount = page.customStrokes.count
        let beforeRevealerCount = page.revealers.count

        page.customStrokes.removeAll { stroke in
            strokeHitsPoint(stroke, point: point, radius: hitRadius)
        }
        page.revealers.removeAll { revealer in
            revealer.frame.insetBy(dx: -8, dy: -8).contains(point)
        }

        if page.customStrokes.count != beforeStrokeCount || page.revealers.count != beforeRevealerCount {
            syncCustomOverlayData()
            onAnnotationsChanged?(page)
        }
    }

    private func strokeHitsPoint(_ stroke: CustomStrokeAnnotation, point: CGPoint, radius: CGFloat) -> Bool {
        let pts = stroke.points.map(\.cgPoint)
        guard pts.count >= 2 else { return false }
        if stroke.shapeKind == .rectangle || stroke.shapeKind == .oval,
           let a = pts.first, let b = pts.last {
            let rect = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
            let outer = rect.insetBy(dx: -radius, dy: -radius)
            let inner = rect.insetBy(dx: radius, dy: radius)
            return outer.contains(point) && !inner.contains(point)
        }
        for idx in 0..<(pts.count - 1) {
            if distanceFromPoint(point, toSegmentA: pts[idx], b: pts[idx + 1]) <= radius {
                return true
            }
        }
        return false
    }

    private func distanceFromPoint(_ p: CGPoint, toSegmentA a: CGPoint, b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        guard lenSq > 0.001 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let proj = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
        return hypot(p.x - proj.x, p.y - proj.y)
    }

    private func defaultTextHex() -> String {
        if case .note(_, let theme) = page.kind, theme == .dark {
            return "#FFFFFF"
        }
        return "#1C1C1E"
    }

    private func selectAnnotation(_ id: UUID) {
        selectedAnnotationID = id
        for (key, view) in imageViews { view.isSelected = (key == id) }
        for (key, view) in textBoxViews { view.isSelected = (key == id) }
        onPageActivated?(page)
    }

    private func clearSelection() {
        selectedAnnotationID = nil
        imageViews.values.forEach { $0.isSelected = false }
        textBoxViews.values.forEach { $0.isSelected = false }
    }

    private func updateImage(_ updated: ImageAnnotation) {
        if let idx = page.images.firstIndex(where: { $0.id == updated.id }) {
            page.images[idx] = updated
            onAnnotationsChanged?(page)
        }
    }

    private func deleteImage(_ id: UUID) {
        page.images.removeAll { $0.id == id }
        rebuildAnnotationViews()
        onAnnotationsChanged?(page)
    }

    private func updateTextBox(_ updated: TextBoxAnnotation) {
        if let idx = page.textBoxes.firstIndex(where: { $0.id == updated.id }) {
            page.textBoxes[idx] = updated
            onAnnotationsChanged?(page)
        }
    }

    private func deleteTextBox(_ id: UUID) {
        page.textBoxes.removeAll { $0.id == id }
        rebuildAnnotationViews()
        onAnnotationsChanged?(page)
    }

    // MARK: - UIGestureRecognizerDelegate

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    // MARK: - PKCanvasViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        pendingAutoShape = nil
        onPageActivated?(page)
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        if !currentDockState.useSystemToolPicker && currentDockState.selectedSlot.kind.isEraser {
            onEraserFinished?()
        }
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        if !isApplyingAutoShape,
           let shape = pendingAutoShape,
           let inking = canvasView.tool as? PKInkingTool,
           !canvasView.drawing.strokes.isEmpty {
            pendingAutoShape = nil
            isApplyingAutoShape = true
            var strokes = canvasView.drawing.strokes
            strokes.removeLast()
            let snapped = ShapeSnapper.makePKStroke(
                for: shape,
                using: inking.ink,
                width: max(2, inking.width)
            )
            strokes.append(snapped)
            canvasView.drawing = PKDrawing(strokes: strokes)
            isApplyingAutoShape = false
        }
        onDrawingChanged?(page, canvasView.drawing)
    }
}
