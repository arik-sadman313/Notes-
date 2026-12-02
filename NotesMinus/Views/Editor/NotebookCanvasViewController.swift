import SwiftUI
import UIKit
import PencilKit

// MARK: - SwiftUI Bridge

struct NotebookCanvasView: UIViewControllerRepresentable {
    let noteID: UUID
    @Binding var pages: [NotePage]
    @Binding var activePageIndex: Int
    @Binding var toolMode: EditorToolMode
    @Binding var allowsFingerDrawing: Bool
    @Binding var dockState: ToolDockState
    @Binding var isToolPickerVisible: Bool
    @Binding var isRulerActive: Bool
    @Binding var canUndo: Bool
    @Binding var canRedo: Bool
    @Binding var scrollToPageIndex: Int?
    var zoomPercent: Binding<Int>? = nil
    var selectedAnnotation: Binding<SelectedAnnotationInfo?>? = nil
    var selectedLasso: Binding<LassoSelectionInfo?>? = nil
    var scrollDirection: ScrollDirectionMode = .vertical
    var dockPosition: DockPosition = .bottom
    var isZoomLocked: Bool = false
    var isBottomDockVisible: Bool = true
    let store: LibraryStore
    let commandProxy: CanvasCommandProxy
    var onRequestReturnToPen: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> NotebookCanvasViewController {
        let controller = NotebookCanvasViewController(
            noteID: noteID,
            pages: pages,
            store: store,
            dockState: dockState,
            scrollDirection: scrollDirection,
            dockPosition: dockPosition,
            isZoomLocked: isZoomLocked,
            isBottomDockVisible: isBottomDockVisible
        )
        controller.delegate = context.coordinator
        commandProxy.controller = controller
        return controller
    }

    func updateUIViewController(_ uiViewController: NotebookCanvasViewController, context: Context) {
        context.coordinator.parent = self
        commandProxy.controller = uiViewController
        uiViewController.update(
            pages: pages,
            toolMode: toolMode,
            allowsFingerDrawing: allowsFingerDrawing,
            dockState: dockState,
            isToolPickerVisible: isToolPickerVisible,
            isRulerActive: isRulerActive,
            scrollDirection: scrollDirection,
            dockPosition: dockPosition,
            isZoomLocked: isZoomLocked,
            isBottomDockVisible: isBottomDockVisible
        )
        if let target = scrollToPageIndex {
            DispatchQueue.main.async {
                uiViewController.scrollToPage(index: target, animated: true)
                self.scrollToPageIndex = nil
            }
        }
    }

    final class Coordinator: NSObject, NotebookCanvasViewControllerDelegate {
        var parent: NotebookCanvasView

        nonisolated init(_ parent: NotebookCanvasView) {
            self.parent = parent
        }

        func canvasController(_ controller: NotebookCanvasViewController, didUpdatePages pages: [NotePage]) {
            DispatchQueue.main.async {
                self.parent.pages = pages
            }
        }

        func canvasController(_ controller: NotebookCanvasViewController, didChangeActivePage index: Int) {
            DispatchQueue.main.async {
                if self.parent.activePageIndex != index {
                    self.parent.activePageIndex = index
                }
            }
        }

        func canvasController(_ controller: NotebookCanvasViewController, didUpdateUndoState canUndo: Bool, canRedo: Bool) {
            DispatchQueue.main.async {
                self.parent.canUndo = canUndo
                self.parent.canRedo = canRedo
            }
        }

        func canvasController(_ controller: NotebookCanvasViewController, didChangeZoomPercent percent: Int) {
            DispatchQueue.main.async {
                self.parent.zoomPercent?.wrappedValue = percent
            }
        }

        func canvasController(_ controller: NotebookCanvasViewController, didSelectAnnotation info: SelectedAnnotationInfo?) {
            DispatchQueue.main.async {
                self.parent.selectedAnnotation?.wrappedValue = info
            }
        }

        func canvasController(_ controller: NotebookCanvasViewController, didSelectLasso info: LassoSelectionInfo?) {
            DispatchQueue.main.async {
                self.parent.selectedLasso?.wrappedValue = info
            }
        }

        func canvasControllerDidFinishPlacingTextBox(_ controller: NotebookCanvasViewController) {
            DispatchQueue.main.async {
                if self.parent.toolMode == .text {
                    self.parent.toolMode = .pan
                }
            }
        }

        func canvasControllerDidRequestReturnToPen(_ controller: NotebookCanvasViewController) {
            DispatchQueue.main.async {
                self.parent.onRequestReturnToPen()
            }
        }

        func canvasControllerDidToggleEraserByPencilDoubleTap(_ controller: NotebookCanvasViewController) {
            DispatchQueue.main.async {
                if self.parent.dockState.selectedSlot.kind.isEraser {
                    self.parent.onRequestReturnToPen()
                } else if let eraserSlot = self.parent.dockState.slots.first(where: { $0.kind == .vectorEraser || $0.kind == .pixelEraser }) {
                    self.parent.dockState.selectedSlotID = eraserSlot.id
                }
            }
        }
    }
}

@MainActor
final class CanvasCommandProxy: ObservableObject {
    weak var controller: NotebookCanvasViewController?

    func undo() {
        controller?.performUndo()
    }

    func redo() {
        controller?.performRedo()
    }

    func insertImage(filename: String, imageSize: CGSize) {
        controller?.insertImageOnActivePage(filename: filename, imageSize: imageSize)
    }

    func addTextBox(stickyFillHex: String? = nil) {
        controller?.addTextBoxOnActivePage(stickyFillHex: stickyFillHex)
    }

    func addStamp(kind: StampKind, colorHex: String) {
        controller?.addStampOnActivePage(kind: kind, colorHex: colorHex)
    }

    func setAllRevealers(revealed: Bool) {
        controller?.setAllRevealersOnActivePage(revealed: revealed)
    }

    func clearAllRevealers() {
        controller?.clearAllRevealersOnActivePage()
    }

    func fitToWidth() {
        controller?.zoomToFitWidth(animated: true)
    }

    func zoomIn() {
        controller?.stepZoom(factor: 1.25)
    }

    func zoomOut() {
        controller?.stepZoom(factor: 0.8)
    }

    func clearActivePage() {
        controller?.clearActivePage()
    }

    func deleteSelected() {
        controller?.deleteSelectedAnnotation()
    }

    func duplicateSelected() {
        controller?.duplicateSelectedAnnotation()
    }

    func recolorSelected(_ hex: String) {
        controller?.recolorSelectedAnnotation(hex: hex)
    }

    func editSelectedText() {
        controller?.editSelectedTextBox()
    }

    func clearSelection() {
        controller?.clearAnnotationSelection()
    }

    func recolorLasso(hex: String) {
        controller?.recolorLassoSelection(hex: hex)
    }

    func copyLasso() {
        controller?.copyLassoSelection()
    }

    func cutLasso() {
        controller?.cutLassoSelection()
    }

    func duplicateLasso() {
        controller?.duplicateLassoSelection()
    }

    func deleteLasso() {
        controller?.deleteLassoSelection()
    }

    func captureLassoImage() -> UIImage? {
        controller?.captureLassoSelectionImage()
    }

    func clearLasso() {
        controller?.clearLassoSelection()
    }

    func pasteClipboard() {
        controller?.pasteFromClipboardOnActivePage()
    }
}

@MainActor
protocol NotebookCanvasViewControllerDelegate: AnyObject {
    func canvasController(_ controller: NotebookCanvasViewController, didUpdatePages pages: [NotePage])
    func canvasController(_ controller: NotebookCanvasViewController, didChangeActivePage index: Int)
    func canvasController(_ controller: NotebookCanvasViewController, didUpdateUndoState canUndo: Bool, canRedo: Bool)
    func canvasController(_ controller: NotebookCanvasViewController, didChangeZoomPercent percent: Int)
    func canvasController(_ controller: NotebookCanvasViewController, didSelectAnnotation info: SelectedAnnotationInfo?)
    func canvasController(_ controller: NotebookCanvasViewController, didSelectLasso info: LassoSelectionInfo?)
    func canvasControllerDidFinishPlacingTextBox(_ controller: NotebookCanvasViewController)
    func canvasControllerDidRequestReturnToPen(_ controller: NotebookCanvasViewController)
    func canvasControllerDidToggleEraserByPencilDoubleTap(_ controller: NotebookCanvasViewController)
}

// MARK: - Touch-Friendly Canvas ScrollView

final class CanvasScrollView: UIScrollView {
    override func touchesShouldCancel(in view: UIView) -> Bool {
        var cursor: UIView? = view
        while let v = cursor, v !== self {
            if v is UIControl || v is PKCanvasView || v is AnnotationStampView || v is AnnotationImageView || v is AnnotationTextBoxView || v is LassoOverlayView || v is CustomInkOverlayView {
                return false
            }
            cursor = v.superview
        }
        return super.touchesShouldCancel(in: view)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer, gestureRecognizer.numberOfTouches == 1 {
            let loc = gestureRecognizer.location(in: self)
            if let hit = hitTest(loc, with: nil) {
                var cursor: UIView? = hit
                while let v = cursor, v !== self {
                    if let custom = v as? CustomInkOverlayView {
                        let pt = gestureRecognizer.location(in: custom)
                        if custom.isDrawModeActive && !custom.activeSlot.kind.isPencilKitTool && custom.activeSlot.kind != .lasso {
                            if custom.allowsFingerDrawing || custom.hasActiveStroke || custom.hasRevealer(at: pt) {
                                return false
                            }
                        } else if custom.hasRevealer(at: pt) {
                            return false
                        }
                    }
                    if let lasso = v as? LassoOverlayView {
                        let pt = gestureRecognizer.location(in: lasso)
                        if lasso.shouldYieldScrollPan(at: pt) {
                            return false
                        }
                    }
                    if v is AnnotationStampView || v is AnnotationImageView || v is AnnotationTextBoxView || v is UIControl {
                        return false
                    }
                    cursor = v.superview
                }
            }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }
}

// MARK: - View Controller

final class NotebookCanvasViewController: UIViewController, UIScrollViewDelegate, UIPencilInteractionDelegate {
    weak var delegate: NotebookCanvasViewControllerDelegate?

    private let noteID: UUID
    private let store: LibraryStore

    let scrollView = CanvasScrollView()
    let contentView = UIView()
    private let activeMetricsProxy = UIView(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
    private var toolPicker: PKToolPicker?

    private var pages: [NotePage]
    private var pageFrames: [CGRect] = []
    private var mountedPages: [UUID: PageContainerView] = [:]

    private var dockState: ToolDockState
    private var toolMode: EditorToolMode = .draw
    private var allowsFingerDrawing: Bool = true
    private var isToolPickerVisible: Bool = true
    private var isRulerActive: Bool = false
    private var scrollDirection: ScrollDirectionMode = .vertical
    private var dockPosition: DockPosition = .bottom
    private var isZoomLocked: Bool = false
    private var isBottomDockVisible: Bool = true
    private var activePageIndex: Int = 0
    private var hasAppliedInitialZoom = false
    private var hasAppliedInitialToolState = false
    private var pendingScrollToPageIndex: Int?
    private var isProgrammaticScroll = false
    private var lastReportedCanUndo: Bool?
    private var lastReportedCanRedo: Bool?

    private var pendingDrawings: [UUID: (NotePage, PKDrawing)] = [:]
    private var drawingSaveWorkItems: [UUID: DispatchWorkItem] = [:]
    private var recentlyBroadcastedDrawingPageIDs: Set<UUID> = []
    private var recentlyBroadcastedPagesNote = false

    private var globalUndoPageIDs: [UUID] = []
    private var globalRedoPageIDs: [UUID] = []

    private var pagesObserver: NSObjectProtocol?
    private var drawingObserver: NSObjectProtocol?
    private var resignObserver: NSObjectProtocol?
    private var bgObserver: NSObjectProtocol?

    private let pageSpacing: CGFloat = 24
    private let horizontalPadding: CGFloat = 20
    private let verticalPadding: CGFloat = 24

    init(
        noteID: UUID,
        pages: [NotePage],
        store: LibraryStore,
        dockState: ToolDockState,
        scrollDirection: ScrollDirectionMode,
        dockPosition: DockPosition = .bottom,
        isZoomLocked: Bool = false,
        isBottomDockVisible: Bool
    ) {
        self.noteID = noteID
        self.pages = pages
        self.store = store
        self.dockState = dockState
        self.scrollDirection = scrollDirection
        self.dockPosition = dockPosition
        self.isZoomLocked = isZoomLocked
        self.isBottomDockVisible = isBottomDockVisible
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let pagesObserver { NotificationCenter.default.removeObserver(pagesObserver) }
        if let drawingObserver { NotificationCenter.default.removeObserver(drawingObserver) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        if let bgObserver { NotificationCenter.default.removeObserver(bgObserver) }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.systemGroupedBackground

        scrollView.frame = view.bounds
        scrollView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.delegate = self
        scrollView.minimumZoomScale = 0.35
        scrollView.maximumZoomScale = 4.0
        scrollView.bouncesZoom = true
        scrollView.delaysContentTouches = false
        scrollView.canCancelContentTouches = false
        scrollView.keyboardDismissMode = .interactive
        scrollView.accessibilityIdentifier = "canvas.scrollView"
        view.addSubview(scrollView)

        scrollView.addSubview(contentView)

        activeMetricsProxy.isUserInteractionEnabled = false
        activeMetricsProxy.frame = CGRect(x: 8, y: 8, width: 12, height: 12)
        activeMetricsProxy.backgroundColor = UIColor.white.withAlphaComponent(0.01)
        activeMetricsProxy.isAccessibilityElement = true
        activeMetricsProxy.accessibilityIdentifier = "canvas.metrics"
        activeMetricsProxy.accessibilityLabel = "Canvas Metrics"
        view.addSubview(activeMetricsProxy)

        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = self
        view.addInteraction(pencilInteraction)

        setupSyncObservers()
        recalculateLayout(forceRemount: true)
        applyToolStateToMountedPages()
        hasAppliedInitialToolState = true
        updateActiveMetricsProxy()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setupToolPickerIfNeeded()
        if !hasAppliedInitialZoom && !pages.isEmpty && scrollView.bounds.width > 40 {
            hasAppliedInitialZoom = true
            zoomToFitWidth(animated: false)
        }
        if let pending = pendingScrollToPageIndex {
            pendingScrollToPageIndex = nil
            scrollToPage(index: pending, animated: false)
        }
        updateVisiblePages()
        updateActiveMetricsProxy()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        flushAllPendingDrawings()
        if let first = pages.first {
            store.generateThumbnailNow(for: noteID, firstPage: first)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if !hasAppliedInitialZoom && !pages.isEmpty && scrollView.bounds.width > 40 {
            hasAppliedInitialZoom = true
            zoomToFitWidth(animated: false)
        }
        centerContentIfNeeded()
        updateVisiblePages()
        if let pending = pendingScrollToPageIndex, scrollView.bounds.width > 40 {
            pendingScrollToPageIndex = nil
            scrollToPage(index: pending, animated: false)
        }
    }

    // MARK: - Sync Observers (Split Screen)

    private func setupSyncObservers() {
        pagesObserver = NotificationCenter.default.addObserver(
            forName: .notesMinusPagesDidChange,
            object: noteID,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.recentlyBroadcastedPagesNote else { return }
                let latest = self.store.loadPages(for: self.noteID)
                if latest != self.pages {
                    self.pages = latest
                    self.recalculateLayout(forceRemount: false)
                    self.delegate?.canvasController(self, didUpdatePages: latest)
                }
            }
        }

        drawingObserver = NotificationCenter.default.addObserver(
            forName: .notesMinusDrawingDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let changedPageID = notification.object as? UUID
            MainActor.assumeIsolated {
                guard let self,
                      let changedPageID,
                      !self.recentlyBroadcastedDrawingPageIDs.contains(changedPageID),
                      self.pendingDrawings[changedPageID] == nil,
                      let mounted = self.mountedPages[changedPageID] else {
                    return
                }
                mounted.reloadDrawingFromDisk()
            }
        }

        resignObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.flushAllPendingDrawings()
            }
        }

        bgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.flushAllPendingDrawings()
            }
        }
    }

    // MARK: - Tool Picker

    private func setupToolPickerIfNeeded() {
        guard toolPicker == nil, dockState.useSystemToolPicker else { return }
        toolPicker = PKToolPicker()
        applyToolStateToMountedPages()
    }

    // MARK: - State Updates from SwiftUI

    func update(
        pages: [NotePage],
        toolMode: EditorToolMode,
        allowsFingerDrawing: Bool,
        dockState: ToolDockState,
        isToolPickerVisible: Bool,
        isRulerActive: Bool,
        scrollDirection: ScrollDirectionMode,
        dockPosition: DockPosition = .bottom,
        isZoomLocked: Bool = false,
        isBottomDockVisible: Bool
    ) {
        let directionChanged = self.scrollDirection != scrollDirection
        let pagesChanged = self.pages != pages
        let dockVisibilityChanged = (self.isBottomDockVisible != isBottomDockVisible) || (self.dockPosition != dockPosition)
        let zoomLockChanged = self.isZoomLocked != isZoomLocked
        let toolStateChanged = !hasAppliedInitialToolState
            || self.toolMode != toolMode
            || self.allowsFingerDrawing != allowsFingerDrawing
            || self.dockState != dockState
            || self.isToolPickerVisible != isToolPickerVisible
            || self.isRulerActive != isRulerActive
        let needPickerInit = dockState.useSystemToolPicker && toolPicker == nil

        self.toolMode = toolMode
        self.allowsFingerDrawing = allowsFingerDrawing
        self.dockState = dockState
        self.isToolPickerVisible = isToolPickerVisible
        self.isRulerActive = isRulerActive
        self.scrollDirection = scrollDirection
        self.dockPosition = dockPosition
        self.isZoomLocked = isZoomLocked
        self.isBottomDockVisible = isBottomDockVisible

        if zoomLockChanged {
            applyZoomLockState()
        }

        if needPickerInit {
            setupToolPickerIfNeeded()
        }

        if pagesChanged || directionChanged {
            self.pages = pages
            recalculateLayout(forceRemount: false)
            if directionChanged {
                zoomToFitWidth(animated: true)
            }
        } else if dockVisibilityChanged {
            centerContentIfNeeded()
        }

        if toolStateChanged || needPickerInit || dockState.useSystemToolPicker {
            applyToolStateToMountedPages()
            hasAppliedInitialToolState = true
        }
        notifyUndoState()
    }

    private func applyZoomLockState() {
        scrollView.pinchGestureRecognizer?.isEnabled = !isZoomLocked
        if isZoomLocked {
            let z = scrollView.zoomScale
            scrollView.minimumZoomScale = z
            scrollView.maximumZoomScale = z
        } else {
            scrollView.minimumZoomScale = 0.35
            scrollView.maximumZoomScale = 4.0
        }
    }

    // MARK: - Virtualized Layout & Page Mounting

    private func recalculateLayout(forceRemount: Bool) {
        let currentIDs = Set(pages.map(\.id))

        for (mountedID, container) in mountedPages where forceRemount || !currentIDs.contains(mountedID) {
            flushDrawingSave(for: mountedID)
            container.removeFromSuperview()
            mountedPages.removeValue(forKey: mountedID)
        }

        var frames: [CGRect] = []
        frames.reserveCapacity(pages.count)
        let totalWidth: CGFloat
        let totalHeight: CGFloat

        if scrollDirection == .vertical {
            let maxWidth = max(pages.map(\.size.width).max() ?? 768, 320)
            totalWidth = maxWidth + horizontalPadding * 2
            var currentY = verticalPadding

            for page in pages {
                let sz = page.size
                let originX = (totalWidth - sz.width) * 0.5
                frames.append(CGRect(x: originX, y: currentY, width: sz.width, height: sz.height))
                currentY += sz.height + pageSpacing
            }

            totalHeight = max(200, currentY - pageSpacing + verticalPadding)
        } else {
            let maxHeight = max(pages.map(\.size.height).max() ?? 994, 320)
            totalHeight = maxHeight + verticalPadding * 2
            var currentX = horizontalPadding

            for page in pages {
                let sz = page.size
                let originY = (totalHeight - sz.height) * 0.5
                frames.append(CGRect(x: currentX, y: originY, width: sz.width, height: sz.height))
                currentX += sz.width + pageSpacing
            }

            totalWidth = max(200, currentX - pageSpacing + horizontalPadding)
        }

        // Preserve unscaled logical bounds when UIScrollView has a non-identity zoom transform;
        // assigning contentView.frame while zoomed shrinks contentView.bounds by 1 / zoomScale and clips hit-testing.
        let currentScale = max(0.1, scrollView.zoomScale)
        contentView.bounds = CGRect(x: 0, y: 0, width: totalWidth, height: totalHeight)
        contentView.center = CGPoint(
            x: totalWidth * currentScale * 0.5,
            y: totalHeight * currentScale * 0.5
        )

        pageFrames = frames
        scrollView.contentSize = CGSize(
            width: totalWidth * currentScale,
            height: totalHeight * currentScale
        )

        for (idx, page) in pages.enumerated() {
            if let existing = mountedPages[page.id] {
                existing.frame = frames[idx]
                existing.syncPageMetadata(page)
            }
        }

        if activePageIndex >= pages.count {
            activePageIndex = max(0, pages.count - 1)
        }

        centerContentIfNeeded()
        updateVisiblePages()
    }

    private func updateVisiblePages() {
        guard !pages.isEmpty, pageFrames.count == pages.count else { return }

        let visibleInContent = scrollView.convert(scrollView.bounds, to: contentView)
        let mountPadX = scrollDirection == .horizontal ? max(400, visibleInContent.width * 1.2) : 120
        let mountPadY = scrollDirection == .vertical ? max(400, visibleInContent.height * 1.2) : 120
        let mountRect = visibleInContent.insetBy(dx: -mountPadX, dy: -mountPadY)
        let evictRect = visibleInContent.insetBy(dx: -mountPadX * 1.8, dy: -mountPadY * 1.8)

        let activeID = pages.indices.contains(activePageIndex) ? pages[activePageIndex].id : nil

        if mountedPages.count > 10 {
            for (idx, page) in pages.enumerated() {
                guard page.id != activeID,
                      mountedPages[page.id] != nil,
                      !evictRect.intersects(pageFrames[idx]) else {
                    continue
                }
                flushDrawingSave(for: page.id)
                mountedPages[page.id]?.removeFromSuperview()
                mountedPages.removeValue(forKey: page.id)
            }
        }

        for (idx, page) in pages.enumerated() {
            let frame = pageFrames[idx]
            let shouldMount = mountRect.intersects(frame) || page.id == activeID
            if shouldMount, mountedPages[page.id] == nil {
                mountPage(at: idx, frame: frame)
            }
        }
    }

    private func mountPage(at index: Int, frame: CGRect) {
        let page = pages[index]
        let container = PageContainerView(
            page: page,
            noteID: noteID,
            store: store,
            dockState: dockState
        )
        container.frame = frame

        container.onDrawingChanged = { [weak self] drawing in
            guard let self, let livePage = self.pages.first(where: { $0.id == page.id }) else { return }
            self.scheduleDrawingSave(drawing, for: livePage)
            self.notifyUndoState()
        }

        container.onAnnotationsChanged = { [weak self] updatedPage in
            guard let self, let idx = self.pages.firstIndex(where: { $0.id == updatedPage.id }) else { return }
            self.pages[idx] = updatedPage
            self.recentlyBroadcastedPagesNote = true
            self.store.savePages(self.pages, for: self.noteID, broadcast: true)
            self.recentlyBroadcastedPagesNote = false
            self.delegate?.canvasController(self, didUpdatePages: self.pages)
            self.notifyUndoState()
        }

        container.onSnapshotMutated = { [weak self] in
            guard let self else { return }
            self.globalUndoPageIDs.append(page.id)
            if self.globalUndoPageIDs.count > 80 {
                self.globalUndoPageIDs.removeFirst()
            }
            self.globalRedoPageIDs.removeAll()
            self.notifyUndoState()
        }

        container.onUndoStateChanged = { [weak self] in
            self?.notifyUndoState()
        }

        container.onSelectionChanged = { [weak self] info in
            guard let self else { return }
            self.delegate?.canvasController(self, didSelectAnnotation: info)
        }

        container.onLassoSelectionChanged = { [weak self] info in
            guard let self else { return }
            self.updateActiveMetricsProxy()
            self.delegate?.canvasController(self, didSelectLasso: info)
        }

        container.onTextBoxPlaced = { [weak self] in
            guard let self else { return }
            self.delegate?.canvasControllerDidFinishPlacingTextBox(self)
        }

        container.onReturnToPenRequested = { [weak self] in
            guard let self else { return }
            self.delegate?.canvasControllerDidRequestReturnToPen(self)
        }

        container.onDidBecomeActive = { [weak self] in
            guard let self, let idx = self.pages.firstIndex(where: { $0.id == page.id }) else { return }
            if self.activePageIndex != idx {
                self.activePageIndex = idx
                self.delegate?.canvasController(self, didChangeActivePage: idx)
            }
        }

        container.onCanvasViewReplaced = { [weak self, weak container] oldCanvas, newCanvas in
            guard let self, let container, let toolPicker = self.toolPicker else { return }
            toolPicker.setVisible(false, forFirstResponder: oldCanvas)
            toolPicker.removeObserver(oldCanvas)
            let isDrawing = (self.toolMode == .draw)
            let shouldShowSystemPicker = isDrawing && self.isToolPickerVisible && self.dockState.useSystemToolPicker
            toolPicker.setVisible(shouldShowSystemPicker, forFirstResponder: newCanvas)
            toolPicker.addObserver(newCanvas)
            if shouldShowSystemPicker && container.page.id == self.pages[safe: self.activePageIndex]?.id {
                newCanvas.becomeFirstResponder()
            }
        }

        configureToolState(for: container)
        contentView.addSubview(container)
        mountedPages[page.id] = container
    }

    private func configureToolState(for container: PageContainerView) {
        let isDrawing = (toolMode == .draw)
        let shouldShowSystemPicker = isDrawing && isToolPickerVisible && dockState.useSystemToolPicker
        if container.isDrawModeActive != isDrawing {
            container.isDrawModeActive = isDrawing
        }
        let isText = (toolMode == .text)
        if container.isTextBoxCreationMode != isText {
            container.isTextBoxCreationMode = isText
        }
        container.setAllowsFingerDrawing(allowsFingerDrawing)
        container.applyToolDockState(dockState)
        let usePKCanvas = isDrawing && dockState.selectedSlot.kind.isPencilKitTool && (dockState.selectedSlot.kind != .lasso)
        if container.canvasView.isUserInteractionEnabled != usePKCanvas {
            container.canvasView.isUserInteractionEnabled = usePKCanvas
        }
        container.setRulerActive(isRulerActive)

        if let toolPicker {
            toolPicker.setVisible(shouldShowSystemPicker, forFirstResponder: container.canvasView)
            toolPicker.addObserver(container.canvasView)
            if shouldShowSystemPicker && container.page.id == pages[safe: activePageIndex]?.id {
                container.canvasView.becomeFirstResponder()
            } else if !shouldShowSystemPicker && container.canvasView.isFirstResponder {
                container.canvasView.resignFirstResponder()
            }
        }
    }

    private func applyToolStateToMountedPages() {
        let isDrawing = (toolMode == .draw)
        scrollView.isScrollEnabled = true
        let requireTwoFingersToPan = isDrawing && allowsFingerDrawing
        scrollView.panGestureRecognizer.minimumNumberOfTouches = requireTwoFingersToPan ? 2 : 1
        scrollView.canCancelContentTouches = !requireTwoFingersToPan
        if isDrawing {
            scrollView.panGestureRecognizer.allowedTouchTypes = [
                NSNumber(value: UITouch.TouchType.direct.rawValue),
                NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)
            ]
        } else {
            scrollView.panGestureRecognizer.allowedTouchTypes = [
                NSNumber(value: UITouch.TouchType.direct.rawValue),
                NSNumber(value: UITouch.TouchType.pencil.rawValue),
                NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)
            ]
        }

        for container in mountedPages.values {
            configureToolState(for: container)
        }
    }

    // MARK: - Debounced Drawing Persistence

    private func scheduleDrawingSave(_ drawing: PKDrawing, for page: NotePage) {
        pendingDrawings[page.id] = (page, drawing)
        drawingSaveWorkItems[page.id]?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            self?.flushDrawingSave(for: page.id)
        }
        drawingSaveWorkItems[page.id] = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: workItem)
    }

    private func flushDrawingSave(for pageID: UUID) {
        drawingSaveWorkItems[pageID]?.cancel()
        drawingSaveWorkItems.removeValue(forKey: pageID)
        guard let (page, drawing) = pendingDrawings.removeValue(forKey: pageID) else { return }
        recentlyBroadcastedDrawingPageIDs.insert(pageID)
        store.saveDrawing(drawing, for: page, in: noteID, broadcast: true)
        recentlyBroadcastedDrawingPageIDs.remove(pageID)
    }

    private func flushAllPendingDrawings() {
        let keys = Array(pendingDrawings.keys)
        for id in keys {
            flushDrawingSave(for: id)
        }
    }

    // MARK: - Commands

    func performUndo() {
        while let targetPageID = globalUndoPageIDs.last {
            if let container = mountedPages[targetPageID], container.canUndoPage {
                _ = globalUndoPageIDs.popLast()
                if container.undoPage() {
                    globalRedoPageIDs.append(targetPageID)
                    if let idx = pages.firstIndex(where: { $0.id == targetPageID }) {
                        activePageIndex = idx
                        delegate?.canvasController(self, didChangeActivePage: idx)
                    }
                    notifyUndoState()
                    return
                }
            } else {
                _ = globalUndoPageIDs.popLast()
            }
        }

        if let container = activeContainer, container.undoPage() {
            globalRedoPageIDs.append(container.page.id)
        }
        notifyUndoState()
    }

    func performRedo() {
        while let targetPageID = globalRedoPageIDs.last {
            if let container = mountedPages[targetPageID], container.canRedoPage {
                _ = globalRedoPageIDs.popLast()
                if container.redoPage() {
                    globalUndoPageIDs.append(targetPageID)
                    if let idx = pages.firstIndex(where: { $0.id == targetPageID }) {
                        activePageIndex = idx
                        delegate?.canvasController(self, didChangeActivePage: idx)
                    }
                    notifyUndoState()
                    return
                }
            } else {
                _ = globalRedoPageIDs.popLast()
            }
        }

        if let container = activeContainer, container.redoPage() {
            globalUndoPageIDs.append(container.page.id)
        }
        notifyUndoState()
    }

    func insertImageOnActivePage(filename: String, imageSize: CGSize) {
        guard let container = ensureActivePageMounted() else { return }
        container.addImageAnnotation(filename: filename, imageSize: imageSize)
    }

    func addTextBoxOnActivePage(stickyFillHex: String?) {
        guard let container = ensureActivePageMounted() else { return }
        container.addTextBoxAtCenter(stickyFillHex: stickyFillHex)
    }

    func addStampOnActivePage(kind: StampKind, colorHex: String) {
        guard let container = ensureActivePageMounted() else { return }
        container.addStampAnnotation(kind: kind, colorHex: colorHex)
    }

    func deleteSelectedAnnotation() {
        mountedPages.values.forEach { $0.deleteSelectedAnnotation() }
    }

    func duplicateSelectedAnnotation() {
        mountedPages.values.forEach { $0.duplicateSelectedAnnotation() }
    }

    func recolorSelectedAnnotation(hex: String) {
        mountedPages.values.forEach { $0.recolorSelectedAnnotation(hex: hex) }
    }

    func editSelectedTextBox() {
        mountedPages.values.forEach { $0.editSelectedTextBox() }
    }

    func clearAnnotationSelection() {
        mountedPages.values.forEach { $0.clearSelection() }
    }

    private var activeLassoContainer: PageContainerView? {
        mountedPages.values.first(where: { $0.lassoOverlay.hasSelection }) ?? activeContainer
    }

    func recolorLassoSelection(hex: String) {
        activeLassoContainer?.lassoOverlay.recolorSelection(hex: hex)
    }

    func copyLassoSelection() {
        activeLassoContainer?.lassoOverlay.copySelectionToClipboard()
    }

    func cutLassoSelection() {
        activeLassoContainer?.lassoOverlay.cutSelectionToClipboard()
    }

    func duplicateLassoSelection() {
        activeLassoContainer?.lassoOverlay.duplicateSelection()
    }

    func deleteLassoSelection() {
        activeLassoContainer?.lassoOverlay.deleteSelection()
    }

    func captureLassoSelectionImage() -> UIImage? {
        activeLassoContainer?.lassoOverlay.captureSelectionImage()
    }

    func clearLassoSelection() {
        mountedPages.values.forEach { $0.lassoOverlay.clearSelection() }
    }

    func pasteFromClipboardOnActivePage() {
        guard let container = ensureActivePageMounted() else { return }
        container.pasteFromClipboard()
    }

    func setAllRevealersOnActivePage(revealed: Bool) {
        guard let container = ensureActivePageMounted() else { return }
        container.setAllRevealers(revealed: revealed)
    }

    func clearAllRevealersOnActivePage() {
        guard let container = ensureActivePageMounted() else { return }
        container.clearAllRevealers()
    }

    func clearActivePage() {
        guard let container = ensureActivePageMounted() else { return }
        let hadContent = !container.canvasView.drawing.strokes.isEmpty
            || !container.page.customStrokes.isEmpty
            || !container.page.revealers.isEmpty
            || !container.page.textBoxes.isEmpty
            || !container.page.images.isEmpty
            || !container.page.stamps.isEmpty
        guard hadContent else { return }

        container.clearAllContent()
        flushDrawingSave(for: container.page.id)
        notifyUndoState()
    }

    func zoomToFitWidth(animated: Bool) {
        guard scrollView.bounds.width > 40 else { return }
        let targetWidth = pages[safe: activePageIndex]?.size.width ?? (pages.first?.size.width ?? 768)
        let availableWidth = max(240, scrollView.bounds.width - 24)
        let desired = availableWidth / max(1, targetWidth)
        let clamped = max(0.35, min(4.0, desired))
        scrollView.minimumZoomScale = 0.35
        scrollView.maximumZoomScale = 4.0
        scrollView.setZoomScale(clamped, animated: animated)
        applyZoomLockState()
        centerContentIfNeeded()
        delegate?.canvasController(self, didChangeZoomPercent: Int(round(clamped * 100)))
    }

    func stepZoom(factor: CGFloat) {
        let target = max(0.35, min(4.0, scrollView.zoomScale * factor))
        scrollView.minimumZoomScale = 0.35
        scrollView.maximumZoomScale = 4.0
        scrollView.setZoomScale(target, animated: true)
        applyZoomLockState()
        centerContentIfNeeded()
        delegate?.canvasController(self, didChangeZoomPercent: Int(round(target * 100)))
    }

    func scrollToPage(index: Int, animated: Bool) {
        guard pageFrames.indices.contains(index), scrollView.bounds.width > 40 else {
            pendingScrollToPageIndex = index
            return
        }
        let frameInContent = pageFrames[index]
        let scaledFrame = CGRect(
            x: max(0, frameInContent.origin.x * scrollView.zoomScale - 12),
            y: max(0, frameInContent.origin.y * scrollView.zoomScale - 12),
            width: frameInContent.width * scrollView.zoomScale + 24,
            height: min(scrollView.bounds.height, frameInContent.height * scrollView.zoomScale + 24)
        )
        isProgrammaticScroll = true
        scrollView.scrollRectToVisible(scaledFrame, animated: animated)
        activePageIndex = index
        delegate?.canvasController(self, didChangeActivePage: index)
        updateVisiblePages()
        DispatchQueue.main.asyncAfter(deadline: .now() + (animated ? 0.35 : 0.05)) { [weak self] in
            self?.isProgrammaticScroll = false
        }
    }

    private var activeContainer: PageContainerView? {
        guard let page = pages[safe: activePageIndex] else { return mountedPages.values.first }
        return mountedPages[page.id]
    }

    private func ensureActivePageMounted() -> PageContainerView? {
        guard pages.indices.contains(activePageIndex) else { return nil }
        let id = pages[activePageIndex].id
        if mountedPages[id] == nil {
            mountPage(at: activePageIndex, frame: pageFrames[activePageIndex])
        }
        return mountedPages[id]
    }

    private func notifyUndoState() {
        updateActiveMetricsProxy()
        let canUndo = globalUndoPageIDs.contains(where: { mountedPages[$0]?.canUndoPage == true })
            || (activeContainer?.canUndoPage ?? false)
        let canRedo = globalRedoPageIDs.contains(where: { mountedPages[$0]?.canRedoPage == true })
            || (activeContainer?.canRedoPage ?? false)
        if lastReportedCanUndo != canUndo || lastReportedCanRedo != canRedo {
            lastReportedCanUndo = canUndo
            lastReportedCanRedo = canRedo
            delegate?.canvasController(self, didUpdateUndoState: canUndo, canRedo: canRedo)
        }
    }

    private func updateActiveMetricsProxy() {
        guard let c = activeContainer else {
            activeMetricsProxy.accessibilityValue = "unmounted"
            return
        }
        activeMetricsProxy.accessibilityValue = "pk=\(c.canvasView.drawing.strokes.count),custom=\(c.page.customStrokes.count),text=\(c.page.textBoxes.count),stamps=\(c.page.stamps.count),imgs=\(c.page.images.count),rev=\(c.page.revealers.count),lasso=\(c.lassoOverlay.hasSelection ? 1 : 0)"
    }

    private func centerContentIfNeeded() {
        let scaledW = contentView.bounds.width * scrollView.zoomScale
        let scaledH = contentView.bounds.height * scrollView.zoomScale
        let offsetX = max((scrollView.bounds.width - scaledW) * 0.5, 0)
        let offsetY = max((scrollView.bounds.height - scaledH) * 0.5, 16)

        var topInset: CGFloat = max(offsetY, 44)
        var bottomInset: CGFloat = max(offsetY, 28)
        var leftInset: CGFloat = offsetX
        var rightInset: CGFloat = offsetX

        if isBottomDockVisible {
            switch dockPosition {
            case .bottom:
                bottomInset = max(offsetY, 132)
            case .top:
                topInset = max(offsetY, 132)
            case .left:
                leftInset = max(offsetX, 124)
            case .right:
                rightInset = max(offsetX, 124)
            }
        }

        scrollView.contentInset = UIEdgeInsets(
            top: topInset,
            left: leftInset,
            bottom: bottomInset,
            right: rightInset
        )
    }

    private func updateActivePageFromScrollOffset() {
        guard !isProgrammaticScroll else { return }
        let centerInScroll = CGPoint(x: scrollView.bounds.midX, y: scrollView.bounds.midY)
        let centerInContent = scrollView.convert(centerInScroll, to: contentView)

        var bestIndex = activePageIndex
        var bestDist = CGFloat.greatestFiniteMagnitude

        for (index, frame) in pageFrames.enumerated() {
            if frame.contains(centerInContent) {
                bestIndex = index
                break
            }
            let dist = hypot(frame.midX - centerInContent.x, frame.midY - centerInContent.y)
            if dist < bestDist {
                bestDist = dist
                bestIndex = index
            }
        }

        if bestIndex != activePageIndex {
            activePageIndex = bestIndex
            delegate?.canvasController(self, didChangeActivePage: bestIndex)
        }
    }

    // MARK: - UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        contentView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContentIfNeeded()
        updateVisiblePages()
        delegate?.canvasController(self, didChangeZoomPercent: Int(round(scrollView.zoomScale * 100)))
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateVisiblePages()
        updateActivePageFromScrollOffset()
    }

    // MARK: - UIPencilInteractionDelegate

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        let action = UIPencilInteraction.preferredTapAction
        if action == .switchEraser || action == .switchPrevious {
            delegate?.canvasControllerDidToggleEraserByPencilDoubleTap(self)
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
