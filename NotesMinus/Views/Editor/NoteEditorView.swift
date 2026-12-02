import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct NoteEditorView: View {
    let noteID: UUID

    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var pages: [NotePage] = []
    @State private var activePageIndex: Int = 0
    @State private var toolMode: EditorToolMode = .draw
    @State private var allowsFingerDrawing: Bool = true
    @State private var scrollDirection: ScrollDirectionMode = .vertical
    @State private var hasAppliedInitialPrefs = false

    @State private var isToolPickerVisible: Bool = true
    @State private var isRulerActive: Bool = false
    @State private var isDockCollapsed: Bool = false
    @State private var dockState: ToolDockState = Self.loadDockState()
    @State private var lastWritingSlotID: UUID?

    @State private var canUndo: Bool = false
    @State private var canRedo: Bool = false
    @State private var zoomPercent: Int = 100
    @State private var scrollToPageIndex: Int?
    @State private var selectedAnnotation: SelectedAnnotationInfo?
    @State private var selectedLasso: LassoSelectionInfo?
    @State private var isZoomLocked: Bool = false
    @State private var isFullScreenMode: Bool = false
    @ObservedObject private var clipboard = CanvasClipboard.shared

    private enum EditorSheet: Identifiable {
        case pages
        case outlineSearch
        case templatePicker
        case stampPicker
        case splitPicker
        case camera
        case share(URL)

        var id: String {
            switch self {
            case .pages: return "pages"
            case .outlineSearch: return "outlineSearch"
            case .templatePicker: return "templatePicker"
            case .stampPicker: return "stampPicker"
            case .splitPicker: return "splitPicker"
            case .camera: return "camera"
            case .share(let u): return "share_\(u.lastPathComponent)"
            }
        }
    }

    @State private var activeSheet: EditorSheet?
    @State private var showingRenameAlert = false
    @State private var showingClearPageConfirm = false
    @State private var renameText = ""

    @State private var showingPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?

    // Study widgets
    @State private var showingScratchpad = false
    @State private var showingCalculator = false
    @State private var showingTimer = false
    @State private var showingAudioBar = false
    @StateObject private var audioManager = AudioRecorderManager()
    @State private var recordings: [AudioRecordingItem] = []

    // Split Screen
    @State private var splitNoteID: UUID?

    @State private var commandProxy = CanvasCommandProxy()

    private static let dockDefaultsKey = "NotesMinus.ToolDockState.v1"

    private var note: NoteMetadata? {
        store.metadata(for: noteID)
    }

    private var isDockCurrentlyVisible: Bool {
        toolMode == .draw
    }

    private var activePage: NotePage? {
        pages.indices.contains(activePageIndex) ? pages[activePageIndex] : nil
    }

    private var isActivePagePDF: Bool {
        guard let activePage, case .pdf = activePage.kind else { return false }
        return true
    }

    private var isActivePageBookmarked: Bool {
        activePage?.isBookmarked ?? false
    }

    private var dockPositionBinding: Binding<DockPosition> {
        Binding(
            get: { store.preferences.dockPosition },
            set: { store.preferences.dockPosition = $0 }
        )
    }

    private var favoriteColorsBinding: Binding<[String]> {
        Binding(
            get: { store.preferences.favoriteColorHexes },
            set: { store.preferences.favoriteColorHexes = $0 }
        )
    }

    private var accessoryBottomPadding: CGFloat {
        (isDockCurrentlyVisible && !isDockCollapsed && store.preferences.dockPosition == .bottom && !dockState.useSystemToolPicker)
            ? 124
            : 22
    }

    var body: some View {
        ZStack {
            mainCanvasSplitRow
            hudOverlayView
            widgetsOverlayView
            selectedAnnotationOverlayView
            lassoSelectionOverlayView

            if isDockCurrentlyVisible {
                dockContainerView
            }
        }
        .navigationTitle(note?.title ?? "Notebook")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar(isFullScreenMode ? .hidden : .visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 10) {
                    Button {
                        activeSheet = .pages
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .foregroundStyle(.primary)
                    }
                    .help("Pages")

                    Button {
                        activeSheet = .outlineSearch
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.primary)
                    }
                    .help("Outline, Bookmarks & Search")
                }
            }

            ToolbarItem(placement: .principal) {
                Picker("Mode", selection: $toolMode) {
                    ForEach(EditorToolMode.allCases) { mode in
                        Image(systemName: mode.systemImage).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 168)
                .accessibilityIdentifier("editor.modePicker")
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    commandProxy.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .foregroundStyle(canUndo ? Color.primary : Color.secondary.opacity(0.45))
                }
                .disabled(!canUndo)
                .help("Undo")
                .accessibilityIdentifier("editor.undoButton")

                Button {
                    commandProxy.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .foregroundStyle(canRedo ? Color.primary : Color.secondary.opacity(0.45))
                }
                .disabled(!canRedo)
                .help("Redo")
                .accessibilityIdentifier("editor.redoButton")

                Button {
                    allowsFingerDrawing.toggle()
                } label: {
                    Image(systemName: allowsFingerDrawing ? "hand.draw.fill" : "pencil.tip.crop.circle")
                        .foregroundStyle(allowsFingerDrawing ? Color.accentColor : Color.primary)
                }
                .help(allowsFingerDrawing ? "Finger & Pencil Writing ON" : "Apple Pencil Only (Finger scrolls)")
                .accessibilityIdentifier("editor.fingerToggle")

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isFullScreenMode.toggle()
                    }
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .foregroundStyle(.primary)
                }
                .help("Focus Full-Screen Mode")
            }

            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Section("Insert") {
                        Button {
                            toolMode = .pan
                            commandProxy.addTextBox()
                        } label: {
                            Label("Add Text Box", systemImage: "textbox")
                        }

                        Button {
                            toolMode = .pan
                            commandProxy.addTextBox(stickyFillHex: "#FFF9C4")
                        } label: {
                            Label("Add Sticky Note", systemImage: "note.text")
                        }

                        Button {
                            activeSheet = .stampPicker
                        } label: {
                            Label("Shapes, Tables & Math...", systemImage: "square.on.circle")
                        }

                        Button {
                            showingPhotoPicker = true
                        } label: {
                            Label("Insert Photo", systemImage: "photo.badge.plus")
                        }

                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button {
                                activeSheet = .camera
                            } label: {
                                Label("Take Photo...", systemImage: "camera")
                            }
                        }
                    }

                    Section("View & Navigation") {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isFullScreenMode.toggle()
                            }
                        } label: {
                            Label(
                                isFullScreenMode ? "Exit Full-Screen Focus" : "Full-Screen Focus Mode",
                                systemImage: isFullScreenMode ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                            )
                        }

                        Toggle(isOn: $isZoomLocked) {
                            Label("Lock Pinch Zoom", systemImage: isZoomLocked ? "lock.fill" : "lock.open")
                        }

                        Menu {
                            ForEach(DockPosition.allCases) { pos in
                                Button {
                                    store.preferences.dockPosition = pos
                                } label: {
                                    Label(pos.displayName, systemImage: pos.systemImage)
                                }
                            }
                        } label: {
                            Label("Toolbar Position: \(store.preferences.dockPosition.displayName)", systemImage: store.preferences.dockPosition.systemImage)
                        }

                        Button {
                            commandProxy.fitToWidth()
                        } label: {
                            Label("Fit Page to Width", systemImage: "arrow.left.and.right.circle")
                        }

                        Button {
                            scrollDirection = (scrollDirection == .vertical) ? .horizontal : .vertical
                        } label: {
                            Label(
                                scrollDirection == .vertical ? "Switch to Horizontal Pages" : "Switch to Vertical Scroll",
                                systemImage: scrollDirection == .vertical ? "arrow.left.and.right" : "arrow.up.and.down"
                            )
                        }

                        if isActivePagePDF {
                            Button {
                                togglePDFDarkMode()
                            } label: {
                                Label(
                                    (activePage?.pdfDarkFilter ?? false) ? "Disable Dark PDF Filter" : "Dark PDF Reading Mode",
                                    systemImage: "moon"
                                )
                            }

                            Button {
                                toggleRightNoteMargin()
                            } label: {
                                Label(
                                    (activePage?.rightNoteMargin ?? 0) > 0 ? "Remove Right Note Margin" : "Add Right Note Margin",
                                    systemImage: "sidebar.right"
                                )
                            }
                        }
                    }

                    Section("Page Actions") {
                        Button {
                            toggleBookmarkOnActivePage()
                        } label: {
                            Label(
                                isActivePageBookmarked ? "Remove Bookmark" : "Bookmark This Page",
                                systemImage: isActivePageBookmarked ? "bookmark.slash" : "bookmark"
                            )
                        }

                        Button {
                            activeSheet = .templatePicker
                        } label: {
                            Label("Paper Template & Theme", systemImage: "doc.richtext")
                        }

                        Button {
                            addBlankPageAtEnd()
                        } label: {
                            Label("Add Blank Page", systemImage: "doc.badge.plus")
                        }

                        Button {
                            presentInsertPDFPicker()
                        } label: {
                            Label("Insert PDF Pages...", systemImage: "doc.badge.arrow.up")
                        }

                        Button(role: .destructive) {
                            showingClearPageConfirm = true
                        } label: {
                            Label("Clear Current Page", systemImage: "eraser.line.dashed")
                        }
                    }

                    Section("Study Tools") {
                        Button {
                            showingAudioBar.toggle()
                        } label: {
                            Label(showingAudioBar ? "Hide Voice Recorder" : "Voice Recorder", systemImage: "mic.circle")
                        }

                        Button {
                            showingScratchpad.toggle()
                        } label: {
                            Label(showingScratchpad ? "Hide Scratchpad" : "Floating Scratchpad", systemImage: "scribble.variable")
                        }

                        Button {
                            showingCalculator.toggle()
                        } label: {
                            Label(showingCalculator ? "Hide Calculator" : "Calculator", systemImage: "plus.forwardslash.minus")
                        }

                        Button {
                            showingTimer.toggle()
                        } label: {
                            Label(showingTimer ? "Hide Timer" : "Focus Timer / Stopwatch", systemImage: "timer")
                        }
                    }

                    Section("Export & Document") {
                        Button {
                            exportCurrentPDF(bookmarkedOnly: false)
                        } label: {
                            Label("Export Full PDF", systemImage: "square.and.arrow.up")
                        }

                        if pages.contains(where: \.isBookmarked) {
                            Button {
                                exportCurrentPDF(bookmarkedOnly: true)
                            } label: {
                                Label("Export Bookmarked Pages PDF", systemImage: "bookmark.square")
                            }
                        }

                        Button {
                            exportActivePageAsImage()
                        } label: {
                            Label("Export Page as PNG Image", systemImage: "photo")
                        }

                        Button {
                            if splitNoteID != nil {
                                splitNoteID = nil
                            } else {
                                activeSheet = .splitPicker
                            }
                        } label: {
                            Label(splitNoteID == nil ? "Split Screen..." : "Close Split Screen", systemImage: "rectangle.split.2x1")
                        }

                        Button {
                            renameText = note?.title ?? ""
                            showingRenameAlert = true
                        } label: {
                            Label("Rename Note", systemImage: "pencil")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("editor.moreMenu")
            }
        }
        .onAppear {
            pages = store.loadPages(for: noteID)
            recordings = store.loadRecordings(for: noteID)
            if !hasAppliedInitialPrefs {
                allowsFingerDrawing = store.preferences.defaultAllowsFingerDrawing
                scrollDirection = store.preferences.scrollDirection
                hasAppliedInitialPrefs = true
            }
            if dockState.selectedSlot.kind.isInkingPen {
                lastWritingSlotID = dockState.selectedSlot.id
            }
            audioManager.onRecordingCompleted = { url, duration in
                let item = AudioRecordingItem(
                    filename: url.lastPathComponent,
                    title: "Note Audio \(recordings.count + 1)",
                    duration: duration
                )
                recordings.append(item)
                store.saveRecordings(recordings, for: noteID)
            }
        }
        .onDisappear {
            audioManager.stopRecording()
            audioManager.stopPlayback()
            if let first = pages.first {
                store.generateThumbnailNow(for: noteID, firstPage: first)
            }
            store.flushIndexNowIfNeeded()
        }
        .onChange(of: dockState) { _, newValue in
            Self.saveDockState(newValue)
            if newValue.selectedSlot.kind.isInkingPen {
                lastWritingSlotID = newValue.selectedSlot.id
            }
        }
        .photosPicker(isPresented: $showingPhotoPicker, selection: $selectedPhotoItem, matching: .images)
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data),
                   let filename = store.saveImageAsset(data, for: noteID) {
                    toolMode = .pan
                    commandProxy.insertImage(filename: filename, imageSize: uiImage.size)
                }
                selectedPhotoItem = nil
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .pages:
                if let note {
                    PageThumbnailsView(
                        note: note,
                        pages: $pages,
                        activePageIndex: $activePageIndex,
                        store: store
                    ) { chosenIndex in
                        scrollToPageIndex = chosenIndex
                    }
                }

            case .outlineSearch:
                if let note {
                    PDFSearchAndOutlineSheet(
                        note: note,
                        pages: $pages,
                        activePageIndex: $activePageIndex,
                        store: store
                    ) { chosenIndex in
                        scrollToPageIndex = chosenIndex
                    }
                }

            case .templatePicker:
                TemplatePickerSheet(
                    selectedTemplate: currentTemplate(),
                    selectedTheme: currentTheme()
                ) { tpl, thm, applyToAll in
                    applyTemplate(template: tpl, theme: thm, allPages: applyToAll)
                }

            case .stampPicker:
                let dark: Bool = {
                    if case .note(_, let thm)? = activePage?.kind { return thm.isDark }
                    if case .pdf? = activePage?.kind { return activePage?.pdfDarkFilter ?? false }
                    return false
                }()
                StampPickerSheet(defaultColorHex: dockState.selectedSlot.colorHex, onDarkPaper: dark) { kind, colorHex in
                    toolMode = .pan
                    commandProxy.addStamp(kind: kind, colorHex: colorHex)
                }

            case .splitPicker:
                SplitDocumentPickerSheet(store: store, excludingNoteID: noteID) { pickedID in
                    splitNoteID = pickedID
                }

            case .camera:
                CameraImagePickerSheet { captured in
                    if let data = captured.jpegData(compressionQuality: 0.88),
                       let filename = store.saveImageAsset(data, for: noteID) {
                        toolMode = .pan
                        commandProxy.insertImage(filename: filename, imageSize: captured.size)
                    }
                }

            case .share(let url):
                ActivityShareSheet(items: [url])
            }
        }
        .alert("Notice", isPresented: Binding(
            get: { store.lastErrorMessage != nil },
            set: { if !$0 { store.lastErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.lastErrorMessage ?? "")
        }
        .alert("Rename Note", isPresented: $showingRenameAlert) {
            TextField("Title", text: $renameText)
            Button("Save") {
                store.renameNote(id: noteID, newTitle: renameText)
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Clear Page?", isPresented: $showingClearPageConfirm) {
            Button("Clear Page", role: .destructive) {
                commandProxy.clearActivePage()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears all ink, vector strokes, stamps, revealers, text boxes, and images on page \(activePageIndex + 1). You can undo immediately afterward.")
        }
    }

    private func toggleBookmarkOnActivePage() {
        guard pages.indices.contains(activePageIndex) else { return }
        pages[activePageIndex].isBookmarked.toggle()
        store.savePages(pages, for: noteID)
    }

    private func togglePDFDarkMode() {
        guard pages.indices.contains(activePageIndex) else { return }
        pages[activePageIndex].pdfDarkFilter.toggle()
        store.savePages(pages, for: noteID)
    }

    private func toggleRightNoteMargin() {
        guard pages.indices.contains(activePageIndex) else { return }
        let current = pages[activePageIndex].rightNoteMargin
        pages[activePageIndex].rightNoteMargin = current > 0 ? 0 : 280
        store.savePages(pages, for: noteID)
    }

    private func returnToPreviousPenIfNeeded() {
        if let targetID = lastWritingSlotID,
           dockState.slots.contains(where: { $0.id == targetID }) {
            dockState.selectedSlotID = targetID
        } else if let fallback = dockState.slots.first(where: { $0.kind.isInkingPen }) {
            dockState.selectedSlotID = fallback.id
        }
    }

    private func currentTemplate() -> PaperTemplate {
        guard pages.indices.contains(activePageIndex),
              case .note(let template, _) = pages[activePageIndex].kind else {
            return note?.defaultTemplate ?? .lined
        }
        return template
    }

    private func currentTheme() -> PaperTheme {
        guard pages.indices.contains(activePageIndex),
              case .note(_, let theme) = pages[activePageIndex].kind else {
            return note?.defaultTheme ?? .white
        }
        return theme
    }

    private func applyTemplate(template: PaperTemplate, theme: PaperTheme, allPages: Bool) {
        if allPages {
            for idx in pages.indices {
                if case .note = pages[idx].kind {
                    pages[idx].kind = .note(template: template, theme: theme)
                }
            }
        } else if pages.indices.contains(activePageIndex) {
            pages[activePageIndex].kind = .note(template: template, theme: theme)
        }
        store.savePages(pages, for: noteID)
    }

    private func addBlankPageAtEnd() {
        let size = pages.last?.baseContentSize ?? PageOrientation.portrait.pageSize
        let page = NotePage(
            kind: .note(template: currentTemplate(), theme: currentTheme()),
            width: size.width,
            height: size.height
        )
        pages.append(page)
        store.savePages(pages, for: noteID)
        scrollToPageIndex = pages.count - 1
    }

    private func presentInsertPDFPicker() {
        NativeDocumentPicker.presentPDFPicker(allowsMultipleSelection: false) { urls in
            guard let url = urls.first else { return }
            let previousCount = pages.count
            if let updated = store.appendPDF(from: url, to: noteID) {
                pages = updated
                if updated.count > previousCount {
                    scrollToPageIndex = previousCount
                }
            }
        }
    }

    private func exportCurrentPDF(bookmarkedOnly: Bool) {
        guard let note else { return }
        let indices: [Int]? = bookmarkedOnly
            ? pages.enumerated().compactMap { $0.element.isBookmarked ? $0.offset : nil }
            : nil
        if let url = PDFExporter.exportPDF(note: note, pages: pages, store: store, pageIndices: indices) {
            activeSheet = .share(url)
        }
    }

    private func exportActivePageAsImage() {
        guard let note, let page = activePage else { return }
        if let url = PDFExporter.exportPageAsImage(note: note, page: page, store: store) {
            activeSheet = .share(url)
        }
    }

    private static let eraserMigrationKey = "NotesMinus.MigratedEraserDefault.250"

    private static func loadDockState() -> ToolDockState {
        guard let data = UserDefaults.standard.data(forKey: dockDefaultsKey),
              var state = try? JSONDecoder().decode(ToolDockState.self, from: data) else {
            return ToolDockState()
        }
        if !UserDefaults.standard.bool(forKey: eraserMigrationKey) {
            UserDefaults.standard.set(true, forKey: eraserMigrationKey)
            state.returnToPenAfterEraser = false
            saveDockState(state)
        }
        if !state.selectedSlot.kind.isInkingPen,
           let defaultPen = state.slots.first(where: { $0.kind.isInkingPen }) {
            state.selectedSlotID = defaultPen.id
        }
        return state
    }

    private static func saveDockState(_ state: ToolDockState) {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: dockDefaultsKey)
        }
    }

    @ViewBuilder
    private var mainCanvasSplitRow: some View {
        HStack(spacing: 0) {
            NotebookCanvasView(
                noteID: noteID,
                pages: $pages,
                activePageIndex: $activePageIndex,
                toolMode: $toolMode,
                allowsFingerDrawing: $allowsFingerDrawing,
                dockState: $dockState,
                isToolPickerVisible: $isToolPickerVisible,
                isRulerActive: $isRulerActive,
                canUndo: $canUndo,
                canRedo: $canRedo,
                scrollToPageIndex: $scrollToPageIndex,
                zoomPercent: $zoomPercent,
                selectedAnnotation: $selectedAnnotation,
                selectedLasso: $selectedLasso,
                scrollDirection: scrollDirection,
                dockPosition: store.preferences.dockPosition,
                isZoomLocked: isZoomLocked,
                isBottomDockVisible: isDockCurrentlyVisible && !isDockCollapsed && !dockState.useSystemToolPicker,
                store: store,
                commandProxy: commandProxy,
                onRequestReturnToPen: returnToPreviousPenIfNeeded
            )
            .ignoresSafeArea(.container, edges: .bottom)

            if let splitID = splitNoteID {
                Divider()
                SplitSecondaryPaneView(
                    noteID: splitID,
                    store: store,
                    dockState: $dockState,
                    allowsFingerDrawing: allowsFingerDrawing,
                    scrollDirection: scrollDirection,
                    onClose: {
                        withAnimation { splitNoteID = nil }
                    }
                )
                .frame(minWidth: 280)
            }
        }
    }

    @ViewBuilder
    private var hudOverlayView: some View {
        if isFullScreenMode {
            VStack {
                HStack {
                    Spacer()
                    HStack(spacing: 10) {
                        Text("p.\(min(pages.count, activePageIndex + 1))/\(max(1, pages.count))")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.secondary)

                        Button {
                            commandProxy.undo()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.caption.weight(.semibold))
                        }
                        .disabled(!canUndo)

                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                isFullScreenMode = false
                            }
                        } label: {
                            Label("Exit", systemImage: "arrow.down.right.and.arrow.up.left")
                                .font(.caption.weight(.semibold))
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.ultraThickMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color.primary.opacity(0.18), lineWidth: 1))
                    .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                Spacer()
            }
        } else {
            VStack {
                HStack(spacing: 8) {
                    pageZoomPill
                    pdfControlsPill
                    revealersPill
                    pasteClipboardPill
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                Spacer()
            }
        }
    }

    private var pageZoomPill: some View {
        HStack(spacing: 6) {
            Button {
                if activePageIndex > 0 {
                    scrollToPageIndex = activePageIndex - 1
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(activePageIndex > 0 ? Color.primary : Color.secondary.opacity(0.45))
            }
            .buttonStyle(.plain)
            .disabled(activePageIndex <= 0)

            Button {
                activeSheet = .pages
            } label: {
                Text("p.\(min(pages.count, activePageIndex + 1))/\(max(1, pages.count))")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)

            Button {
                if activePageIndex + 1 < pages.count {
                    scrollToPageIndex = activePageIndex + 1
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(activePageIndex + 1 < pages.count ? Color.primary : Color.secondary.opacity(0.45))
            }
            .buttonStyle(.plain)
            .disabled(activePageIndex + 1 >= pages.count)

            Button {
                addBlankPageAtEnd()
            } label: {
                Image(systemName: "plus")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)
            .help("Add Blank Page")

            Divider().frame(height: 12)

            Button {
                toggleBookmarkOnActivePage()
            } label: {
                Image(systemName: isActivePageBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.caption)
                    .foregroundStyle(isActivePageBookmarked ? Color.orange : Color.primary.opacity(0.75))
            }
            .buttonStyle(.plain)

            Divider().frame(height: 12)

            Menu {
                Button {
                    commandProxy.fitToWidth()
                } label: {
                    Label("Fit to Width", systemImage: "arrow.left.and.right.circle")
                }
                Button {
                    commandProxy.zoomIn()
                } label: {
                    Label("Zoom In", systemImage: "plus.magnifyingglass")
                }
                Button {
                    commandProxy.zoomOut()
                } label: {
                    Label("Zoom Out", systemImage: "minus.magnifyingglass")
                }
                Divider()
                Toggle(isOn: $isZoomLocked) {
                    Label("Lock Pinch Zoom", systemImage: isZoomLocked ? "lock.fill" : "lock.open")
                }
            } label: {
                HStack(spacing: 3) {
                    if isZoomLocked {
                        Image(systemName: "lock.fill")
                            .font(.caption2)
                            .foregroundStyle(Color.orange)
                    }
                    Text("\(zoomPercent)%")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.primary.opacity(0.85))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThickMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.18), lineWidth: 1))
        .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
    }

    @ViewBuilder
    private var pdfControlsPill: some View {
        if isActivePagePDF {
            HStack(spacing: 8) {
                Button {
                    togglePDFDarkMode()
                } label: {
                    Image(systemName: (activePage?.pdfDarkFilter ?? false) ? "moon.fill" : "moon")
                        .font(.caption)
                        .foregroundStyle((activePage?.pdfDarkFilter ?? false) ? Color.indigo : Color.secondary)
                }
                .help("Toggle PDF Dark Reading Filter")

                Button {
                    toggleRightNoteMargin()
                } label: {
                    Image(systemName: (activePage?.rightNoteMargin ?? 0) > 0 ? "sidebar.right" : "rectangle.righthalf.inset.filled")
                        .font(.caption)
                        .foregroundStyle((activePage?.rightNoteMargin ?? 0) > 0 ? Color.accentColor : Color.secondary)
                }
                .help("Toggle Right Note-Taking Margin")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.ultraThickMaterial, in: Capsule())
            .overlay(Capsule().stroke(Color.primary.opacity(0.18), lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
        }
    }

    @ViewBuilder
    private var revealersPill: some View {
        if !(activePage?.revealers.isEmpty ?? true) {
            Menu {
                Button {
                    commandProxy.setAllRevealers(revealed: false)
                } label: {
                    Label("Cover All (Quiz Mode)", systemImage: "eye.slash")
                }
                Button {
                    commandProxy.setAllRevealers(revealed: true)
                } label: {
                    Label("Reveal All Answers", systemImage: "eye")
                }
                Divider()
                Button(role: .destructive) {
                    commandProxy.clearAllRevealers()
                } label: {
                    Label("Delete All Study Tape", systemImage: "trash")
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "rectangle.inset.filled")
                    Text("\(activePage?.revealers.count ?? 0)")
                }
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(.ultraThickMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.18), lineWidth: 1))
                .foregroundStyle(.primary)
                .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
            }
        }
    }

    @ViewBuilder
    private var pasteClipboardPill: some View {
        if clipboard.hasContent {
            Button {
                commandProxy.pasteClipboard()
            } label: {
                Label("Paste", systemImage: "doc.on.clipboard")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(.ultraThickMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color.primary.opacity(0.18), lineWidth: 1))
                    .foregroundStyle(.primary)
                    .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var widgetsOverlayView: some View {
        if showingScratchpad || showingCalculator || showingTimer || showingAudioBar {
            let timerOffset = CGSize(
                width: showingAudioBar ? -294 : 0,
                height: 0
            )
            let calculatorOffset = CGSize(
                width: (!showingAudioBar && showingTimer) ? -256 : 0,
                height: showingAudioBar ? 205 : 0
            )
            let scratchpadOffset = CGSize(
                width: (showingCalculator && !showingAudioBar) || showingAudioBar || showingTimer
                    ? (showingAudioBar && !showingTimer && !showingCalculator ? -294 : -262)
                    : 0,
                height: (showingCalculator && (showingAudioBar || showingTimer)) || (showingAudioBar && showingTimer && !showingCalculator)
                    ? 235
                    : 0
            )

            VStack {
                HStack {
                    Spacer()
                    ZStack(alignment: .topTrailing) {
                        if showingAudioBar {
                            DraggableStudyWidget(initialOffset: .zero) {
                                AudioBarOverlayView(
                                    noteID: noteID,
                                    store: store,
                                    audio: audioManager,
                                    recordings: $recordings,
                                    isPresented: $showingAudioBar
                                )
                            }
                        }
                        if showingTimer {
                            DraggableStudyWidget(initialOffset: timerOffset) {
                                TimerOverlayView(isPresented: $showingTimer)
                            }
                        }
                        if showingCalculator {
                            DraggableStudyWidget(initialOffset: calculatorOffset) {
                                CalculatorOverlayView(isPresented: $showingCalculator)
                            }
                        }
                        if showingScratchpad {
                            DraggableStudyWidget(initialOffset: scratchpadOffset) {
                                ScratchpadOverlayView(isPresented: $showingScratchpad) { sketchImage in
                                    if let data = sketchImage.pngData(),
                                       let filename = store.saveImageAsset(data, for: noteID) {
                                        toolMode = .pan
                                        commandProxy.insertImage(filename: filename, imageSize: sketchImage.size)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.trailing, 14)
                    .padding(.top, 52)
                }
                Spacer()
            }
        }
    }

    @ViewBuilder
    private var selectedAnnotationOverlayView: some View {
        if let selected = selectedAnnotation {
            VStack {
                Spacer()
                SelectedAnnotationBar(
                    info: selected,
                    onEdit: { commandProxy.editSelectedText() },
                    onRecolor: { hex in commandProxy.recolorSelected(hex) },
                    onDuplicate: { commandProxy.duplicateSelected() },
                    onDelete: { commandProxy.deleteSelected() },
                    onDone: { commandProxy.clearSelection() }
                )
                .padding(.bottom, accessoryBottomPadding)
            }
        }
    }

    @ViewBuilder
    private var lassoSelectionOverlayView: some View {
        let showModeBar = isDockCurrentlyVisible && dockState.selectedSlot.kind == .lasso && !dockState.useSystemToolPicker
        if selectedLasso != nil || showModeBar {
            VStack(spacing: 8) {
                Spacer()

                if showModeBar {
                    HStack(spacing: 10) {
                        Picker("Mode", selection: $dockState.lassoRectMode) {
                            Label("Freehand", systemImage: "lasso").tag(false)
                            Label("Rectangle", systemImage: "rectangle.dashed").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 196)

                        Divider().frame(height: 18)

                        Toggle(isOn: $dockState.lassoIncludesAnnotations) {
                            Label("Text & Stamps", systemImage: "text.below.photo")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                        }
                        .toggleStyle(.button)
                        .tint(Color.accentColor)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThickMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color.primary.opacity(0.18), lineWidth: 1))
                    .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
                }

                if let lasso = selectedLasso {
                    LassoActionBar(
                        info: lasso,
                        colors: store.preferences.favoriteColorHexes.isEmpty ? AppPreferences.defaultFavoriteColors : store.preferences.favoriteColorHexes,
                        onRecolor: { hex in commandProxy.recolorLasso(hex: hex) },
                        onCopy: { commandProxy.copyLasso() },
                        onCut: { commandProxy.cutLasso() },
                        onDuplicate: { commandProxy.duplicateLasso() },
                        onPaste: clipboard.hasContent ? { commandProxy.pasteClipboard() } : nil,
                        onCopyScreenshot: {
                            if let img = commandProxy.captureLassoImage() {
                                UIPasteboard.general.image = img
                            }
                        },
                        onShareScreenshot: {
                            if let img = commandProxy.captureLassoImage(), let data = img.pngData() {
                                let url = FileManager.default.temporaryDirectory
                                    .appendingPathComponent("NotesMinus-Lasso-\(Int(Date().timeIntervalSince1970)).png")
                                try? data.write(to: url, options: .atomic)
                                activeSheet = .share(url)
                            }
                        },
                        onInsertCutout: {
                            if let img = commandProxy.captureLassoImage(),
                               let data = img.pngData(),
                               let filename = store.saveImageAsset(data, for: noteID) {
                                commandProxy.clearLasso()
                                toolMode = .pan
                                commandProxy.insertImage(filename: filename, imageSize: img.size)
                            }
                        },
                        onDelete: { commandProxy.deleteLasso() },
                        onDone: { commandProxy.clearLasso() }
                    )
                }
            }
            .padding(.bottom, accessoryBottomPadding)
        }
    }

    @ViewBuilder
    private var dockContainerView: some View {
        let dockView = FloatingToolDock(
            dockState: $dockState,
            isRulerActive: $isRulerActive,
            isCollapsed: $isDockCollapsed,
            dockPosition: dockPositionBinding,
            favoriteColors: favoriteColorsBinding,
            showQuickColorBar: store.preferences.showQuickColorBar,
            onToolActivated: {
                if toolMode != .draw {
                    toolMode = .draw
                }
            },
            onInsertTextBox: {
                toolMode = .pan
                commandProxy.addTextBox()
            },
            onInsertStickyNote: {
                toolMode = .pan
                commandProxy.addTextBox(stickyFillHex: "#FFF9C4")
            },
            onOpenStamps: {
                activeSheet = .stampPicker
            },
            onInsertPhoto: {
                showingPhotoPicker = true
            }
        )

        switch store.preferences.dockPosition {
        case .bottom:
            VStack {
                Spacer()
                dockView
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
            }
        case .top:
            VStack {
                dockView
                    .padding(.horizontal, 10)
                    .padding(.top, isFullScreenMode ? 12 : 46)
                Spacer()
            }
        case .left:
            HStack {
                dockView
                    .padding(.leading, 8)
                    .padding(.vertical, 52)
                Spacer()
            }
        case .right:
            HStack {
                Spacer()
                dockView
                    .padding(.trailing, 8)
                    .padding(.vertical, 52)
            }
        }
    }
}

// MARK: - Split-Screen Secondary Pane

private struct SplitSecondaryPaneView: View {
    let noteID: UUID
    let store: LibraryStore
    @Binding var dockState: ToolDockState
    let allowsFingerDrawing: Bool
    let scrollDirection: ScrollDirectionMode
    let onClose: () -> Void

    @State private var pages: [NotePage] = []
    @State private var activePageIndex: Int = 0
    @State private var toolMode: EditorToolMode = .draw
    @State private var localFingerDrawing: Bool = true
    @State private var isToolPickerVisible: Bool = false
    @State private var canUndo = false
    @State private var canRedo = false
    @State private var scrollToPageIndex: Int?
    @State private var showingPagesSheet = false
    @State private var proxy = CanvasCommandProxy()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(store.metadata(for: noteID)?.title ?? "Reference")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)

                Spacer()

                Button {
                    proxy.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.caption)
                }
                .disabled(!canUndo)

                Button {
                    proxy.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.caption)
                }
                .disabled(!canRedo)

                Button {
                    showingPagesSheet = true
                } label: {
                    Text("\(min(pages.count, activePageIndex + 1))/\(max(1, pages.count))")
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(.secondarySystemFill), in: Capsule())
                }
                .buttonStyle(.plain)

                Picker("Mode", selection: $toolMode) {
                    Image(systemName: "pencil.tip").tag(EditorToolMode.draw)
                    Image(systemName: "hand.point.up.left").tag(EditorToolMode.pan)
                }
                .pickerStyle(.segmented)
                .frame(width: 84)

                Button {
                    localFingerDrawing.toggle()
                } label: {
                    Image(systemName: localFingerDrawing ? "hand.draw.fill" : "pencil.tip.crop.circle")
                        .font(.caption)
                        .foregroundStyle(localFingerDrawing ? Color.accentColor : Color.secondary)
                }

                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(.tertiarySystemBackground))

            NotebookCanvasView(
                noteID: noteID,
                pages: $pages,
                activePageIndex: $activePageIndex,
                toolMode: $toolMode,
                allowsFingerDrawing: $localFingerDrawing,
                dockState: $dockState,
                isToolPickerVisible: $isToolPickerVisible,
                isRulerActive: .constant(false),
                canUndo: $canUndo,
                canRedo: $canRedo,
                scrollToPageIndex: $scrollToPageIndex,
                scrollDirection: scrollDirection,
                isBottomDockVisible: false,
                store: store,
                commandProxy: proxy,
                onRequestReturnToPen: {}
            )
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .onAppear {
            pages = store.loadPages(for: noteID)
            localFingerDrawing = allowsFingerDrawing
        }
        .onReceive(NotificationCenter.default.publisher(for: .notesMinusPagesDidChange)) { notification in
            if let changedID = notification.object as? UUID, changedID == noteID {
                let latest = store.loadPages(for: noteID)
                if latest != pages {
                    pages = latest
                }
            }
        }
        .sheet(isPresented: $showingPagesSheet) {
            if let meta = store.metadata(for: noteID) {
                PageThumbnailsView(
                    note: meta,
                    pages: $pages,
                    activePageIndex: $activePageIndex,
                    store: store
                ) { chosenIndex in
                    scrollToPageIndex = chosenIndex
                }
            }
        }
    }
}

private struct SplitDocumentPickerSheet: View {
    @ObservedObject var store: LibraryStore
    let excludingNoteID: UUID
    let onSelect: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss

    private var candidates: [NoteMetadata] {
        store.index.notes.filter { !$0.isTrashed && $0.documentKind == .notebook && $0.id != excludingNoteID }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(candidates) { doc in
                    Button {
                        onSelect(doc.id)
                        dismiss()
                    } label: {
                        HStack {
                            Image(systemName: doc.hasPDF ? "doc.richtext.fill" : "note.text")
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading) {
                                Text(doc.title)
                                Text("\(doc.pageCount) page\(doc.pageCount == 1 ? "" : "s")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Split Screen Document")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

struct PaperTemplatePreviewThumbnail: View {
    let template: PaperTemplate
    let theme: PaperTheme

    var body: some View {
        Image(uiImage: renderPreview())
            .resizable()
            .scaledToFit()
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.primary.opacity(0.14), lineWidth: 1)
            )
    }

    private func renderPreview() -> UIImage {
        let size = CGSize(width: 140, height: 180)
        let pageSize = CGSize(width: 520, height: 670)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.scaleBy(x: size.width / pageSize.width, y: size.height / pageSize.height)
            PaperTemplateRenderer.draw(
                template: template,
                theme: theme,
                in: CGRect(origin: .zero, size: pageSize),
                context: cg
            )
        }
    }
}

private struct TemplatePickerSheet: View {
    @State var selectedTemplate: PaperTemplate
    @State var selectedTheme: PaperTheme
    @State private var applyToAllPages = false
    let onApply: (PaperTemplate, PaperTheme, Bool) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Paper Theme")
                            .font(.headline)
                            .padding(.horizontal)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(PaperTheme.allCases) { theme in
                                    Button {
                                        selectedTheme = theme
                                    } label: {
                                        VStack(spacing: 6) {
                                            RoundedRectangle(cornerRadius: 10)
                                                .fill(Color(UIColor(hex: theme.backgroundHex)))
                                                .frame(width: 58, height: 42)
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 10)
                                                        .stroke(selectedTheme == theme ? Color.accentColor : Color.secondary.opacity(0.35), lineWidth: selectedTheme == theme ? 2.5 : 1)
                                                )
                                            Text(theme.displayName)
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(.primary)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Template Style")
                            .font(.headline)
                            .padding(.horizontal)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 102, maximum: 130), spacing: 12)], spacing: 14) {
                            ForEach(PaperTemplate.allCases) { tpl in
                                Button {
                                    selectedTemplate = tpl
                                } label: {
                                    VStack(spacing: 6) {
                                        PaperTemplatePreviewThumbnail(template: tpl, theme: selectedTheme)
                                            .frame(height: 118)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .stroke(selectedTemplate == tpl ? Color.accentColor : Color.clear, lineWidth: 2.5)
                                            )
                                        Text(tpl.displayName)
                                            .font(.caption2.weight(selectedTemplate == tpl ? .bold : .medium))
                                            .foregroundStyle(selectedTemplate == tpl ? Color.accentColor : .primary)
                                            .lineLimit(1)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)
                    }

                    Toggle("Apply to all note pages in document", isOn: $applyToAllPages)
                        .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Page Style")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(selectedTemplate, selectedTheme, applyToAllPages)
                        dismiss()
                    }
                }
            }
        }
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

private struct SelectedAnnotationBar: View {
    let info: SelectedAnnotationInfo
    let onEdit: () -> Void
    let onRecolor: (String) -> Void
    let onDuplicate: () -> Void
    let onDelete: () -> Void
    let onDone: () -> Void

    private let chips = ["#FFFFFF", "#1C1C1E", "#007AFF", "#FF3B30", "#34C759", "#FF9500"]

    var body: some View {
        HStack(spacing: 10) {
            Text(info.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            if info.isTextBox {
                Button(action: onEdit) {
                    Label("Edit", systemImage: "keyboard")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            if info.supportsColor {
                HStack(spacing: 6) {
                    ForEach(chips, id: \.self) { hex in
                        Button {
                            onRecolor(hex)
                        } label: {
                            Circle()
                                .fill(Color(UIColor(hex: hex)))
                                .frame(width: 18, height: 18)
                                .overlay(
                                    Circle()
                                        .stroke(
                                            info.colorHex?.uppercased() == hex.uppercased() ? Color.accentColor : Color.primary.opacity(0.3),
                                            lineWidth: info.colorHex?.uppercased() == hex.uppercased() ? 2.5 : 1
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider().frame(height: 18)

            Button(action: onDuplicate) {
                Image(systemName: "plus.square.on.square")
                    .font(.subheadline)
            }
            .help("Duplicate")

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .font(.subheadline)
            }
            .help("Delete")

            Button(action: onDone) {
                Text("Done")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThickMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
    }
}

private struct LassoActionBar: View {
    let info: LassoSelectionInfo
    let colors: [String]
    let onRecolor: (String) -> Void
    let onCopy: () -> Void
    let onCut: () -> Void
    let onDuplicate: () -> Void
    let onPaste: (() -> Void)?
    let onCopyScreenshot: () -> Void
    let onShareScreenshot: () -> Void
    let onInsertCutout: () -> Void
    let onDelete: () -> Void
    let onDone: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Label(info.summaryLabel, systemImage: info.isFreehandRegion ? "lasso" : "rectangle.dashed")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary.opacity(0.88))
                    .lineLimit(1)

                if info.totalItemCount > 0 {
                    Divider().frame(height: 18)

                    HStack(spacing: 6) {
                        ForEach(colors.prefix(5), id: \.self) { hex in
                            Button {
                                onRecolor(hex)
                            } label: {
                                Circle()
                                    .fill(Color(UIColor(hex: hex)))
                                    .frame(width: 19, height: 19)
                                    .overlay(Circle().stroke(Color.primary.opacity(0.45), lineWidth: 1.2))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Divider().frame(height: 18)

                    Button(action: onCopy) {
                        Label("Copy", systemImage: "doc.on.doc")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("lassoBar.copy")

                    Button(action: onCut) {
                        Label("Cut", systemImage: "scissors")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("lassoBar.cut")

                    Button(action: onDuplicate) {
                        Label("Dup", systemImage: "plus.square.on.square")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("lassoBar.duplicate")
                }

                if let onPaste {
                    Button(action: onPaste) {
                        Label("Paste", systemImage: "doc.on.clipboard")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                }

                Menu {
                    Button(action: onCopyScreenshot) {
                        Label("Copy Region Image", systemImage: "camera.viewfinder")
                    }
                    Button(action: onInsertCutout) {
                        Label("Insert Cutout onto Page", systemImage: "photo.badge.plus")
                    }
                    Button(action: onShareScreenshot) {
                        Label("Share / Save PNG...", systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Label("Capture", systemImage: "camera.viewfinder")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.12), in: Capsule())
                }

                if info.totalItemCount > 0 {
                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.red)
                    }
                    .buttonStyle(.plain)
                    .help("Delete Selection")
                }

                Button(action: onDone) {
                    Text("Done")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
                .accessibilityIdentifier("lassoBar.done")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 780)
        .background(.ultraThickMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.18), lineWidth: 1))
        .shadow(color: .black.opacity(0.20), radius: 10, y: 4)
    }
}
