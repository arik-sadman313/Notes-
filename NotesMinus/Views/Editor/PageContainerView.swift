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

// MARK: - Single Page Container (Background + Annotations + PencilKit)

final class PageContainerView: UIView, PKCanvasViewDelegate {
    private(set) var page: NotePage
    let canvasView = PKCanvasView()
    private let paperView = PaperTemplateUIView()
    private let pdfView = TiledPDFPageUIView()
    private let annotationsOverlay = UIView()

    private var selectedAnnotationID: UUID?
    private var textBoxViews: [UUID: AnnotationTextBoxView] = [:]
    private var imageViews: [UUID: AnnotationImageView] = [:]

    var onDrawingChanged: ((NotePage, PKDrawing) -> Void)?
    var onPageActivated: ((NotePage) -> Void)?
    var onAnnotationsChanged: ((NotePage) -> Void)?

    private var imageLoader: ((String) -> UIImage?)?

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

        canvasView.frame = bounds
        canvasView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.isScrollEnabled = false
        canvasView.drawing = drawing
        canvasView.delegate = self
        addSubview(canvasView)

        configureBackground(with: pdfDocument)
        rebuildAnnotationViews()
    }

    func update(
        page: NotePage,
        pdfDocument: PDFDocument?,
        toolMode: EditorToolMode,
        allowsFingerDrawing: Bool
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

        setToolMode(toolMode, allowsFingerDrawing: allowsFingerDrawing)
    }

    private var currentToolMode: EditorToolMode = .draw

    func setToolMode(_ mode: EditorToolMode, allowsFingerDrawing: Bool) {
        currentToolMode = mode
        canvasView.drawingPolicy = allowsFingerDrawing ? .anyInput : .pencilOnly
        switch mode {
        case .draw:
            canvasView.isUserInteractionEnabled = true
            annotationsOverlay.isUserInteractionEnabled = false
            clearSelection()
        case .pan, .text:
            canvasView.isUserInteractionEnabled = false
            annotationsOverlay.isUserInteractionEnabled = true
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
        // Ignore taps inside existing subviews
        for sub in annotationsOverlay.subviews where sub.frame.contains(point) {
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

    // MARK: - PKCanvasViewDelegate

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        onPageActivated?(page)
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        onDrawingChanged?(page, canvasView.drawing)
    }
}
