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
    @State private var allowsFingerDrawing: Bool = false
    @State private var scrollDirection: ScrollDirectionMode = .vertical
    @State private var hasAppliedInitialPrefs = false

    @State private var isToolPickerVisible: Bool = true
    @State private var isRulerActive: Bool = false
    @State private var isDockCollapsed: Bool = false
    @State private var dockState: ToolDockState = Self.loadDockState()
    @State private var lastWritingSlotID: UUID?

    @State private var canUndo: Bool = false
    @State private var canRedo: Bool = false
    @State private var scrollToPageIndex: Int?

    @State private var showingPagesSheet = false
    @State private var showingOutlineSearchSheet = false
    @State private var showingTemplateSheet = false
    @State private var showingSplitPickerSheet = false
    @State private var showingRenameAlert = false
    @State private var showingClearPageConfirm = false
    @State private var renameText = ""

    @State private var showingPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingPDFAppendImporter = false
    @State private var exportedPDFURL: URL?
    @State private var showingShareSheet = false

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
        toolMode == .draw && !dockState.useSystemToolPicker
    }

    private var isActivePageBookmarked: Bool {
        guard pages.indices.contains(activePageIndex) else { return false }
        return pages[activePageIndex].isBookmarked
    }

    var body: some View {
        ZStack {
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
                    scrollDirection: scrollDirection,
                    isBottomDockVisible: isDockCurrentlyVisible && !isDockCollapsed,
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

            // Top-left floating page pill
            VStack {
                HStack {
                    HStack(spacing: 8) {
                        Button {
                            showingPagesSheet = true
                        } label: {
                            Text("Page \(min(pages.count, activePageIndex + 1)) / \(max(1, pages.count))")
                                .font(.caption.monospacedDigit().weight(.semibold))
                        }
                        .buttonStyle(.plain)

                        Button {
                            toggleBookmarkOnActivePage()
                        } label: {
                            Image(systemName: isActivePageBookmarked ? "bookmark.fill" : "bookmark")
                                .font(.caption)
                                .foregroundStyle(isActivePageBookmarked ? Color.orange : Color.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.08), radius: 4, y: 2)

                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                Spacer()
            }

            // Draggable Study Widgets stacked safely without horizontal clipping
            if showingScratchpad || showingCalculator || showingTimer || showingAudioBar {
                VStack {
                    HStack {
                        Spacer()
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .trailing, spacing: 10) {
                                if showingAudioBar {
                                    DraggableStudyWidget {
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
                                    DraggableStudyWidget {
                                        TimerOverlayView(isPresented: $showingTimer)
                                    }
                                }
                                if showingCalculator {
                                    DraggableStudyWidget {
                                        CalculatorOverlayView(isPresented: $showingCalculator)
                                    }
                                }
                                if showingScratchpad {
                                    DraggableStudyWidget {
                                        ScratchpadOverlayView(isPresented: $showingScratchpad)
                                    }
                                }
                            }
                            .padding(.trailing, 14)
                            .padding(.vertical, 8)
                        }
                        .frame(maxHeight: 560)
                    }
                    .padding(.top, 44)
                    Spacer()
                }
            }

            // Custom Floating Tool Dock
            if isDockCurrentlyVisible {
                VStack {
                    Spacer()
                    FloatingToolDock(
                        dockState: $dockState,
                        isRulerActive: $isRulerActive,
                        isCollapsed: $isDockCollapsed
                    )
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            }
        }
        .navigationTitle(note?.title ?? "Notebook")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 10) {
                    Button {
                        showingPagesSheet = true
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .help("Pages")

                    Button {
                        showingOutlineSearchSheet = true
                    } label: {
                        Image(systemName: "magnifyingglass")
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
                .frame(maxWidth: 190)
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    commandProxy.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .disabled(!canUndo)
                .help("Undo")

                Button {
                    commandProxy.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .disabled(!canRedo)
                .help("Redo")

                Button {
                    allowsFingerDrawing.toggle()
                } label: {
                    Image(systemName: allowsFingerDrawing ? "hand.draw.fill" : "pencil.tip.crop.circle")
                        .foregroundStyle(allowsFingerDrawing ? Color.accentColor : Color.primary)
                }
                .help(allowsFingerDrawing ? "Finger Drawing Enabled (Tap for Pencil Only)" : "Apple Pencil Only (Tap for Finger Drawing)")

                Menu {
                    Section("Canvas View") {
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

                        if toolMode == .draw {
                            Button {
                                isToolPickerVisible.toggle()
                            } label: {
                                Label(
                                    isToolPickerVisible ? "Hide Tool Dock" : "Show Tool Dock",
                                    systemImage: "paintbrush"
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
                            showingTemplateSheet = true
                        } label: {
                            Label("Paper Template & Theme", systemImage: "doc.richtext")
                        }

                        Button {
                            addBlankPageAtEnd()
                        } label: {
                            Label("Add Blank Page", systemImage: "doc.badge.plus")
                        }

                        Button {
                            showingPDFAppendImporter = true
                        } label: {
                            Label("Insert PDF Pages...", systemImage: "doc.badge.arrow.up")
                        }

                        Button {
                            showingPhotoPicker = true
                        } label: {
                            Label("Insert Image", systemImage: "photo.badge.plus")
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
                            Label(
                                showingAudioBar ? "Hide Voice Recorder" : "Voice Recorder",
                                systemImage: "mic.circle"
                            )
                        }

                        Button {
                            showingScratchpad.toggle()
                        } label: {
                            Label(
                                showingScratchpad ? "Hide Scratchpad" : "Floating Scratchpad",
                                systemImage: "scribble.variable"
                            )
                        }

                        Button {
                            showingCalculator.toggle()
                        } label: {
                            Label(
                                showingCalculator ? "Hide Calculator" : "Calculator",
                                systemImage: "plus.forwardslash.minus"
                            )
                        }

                        Button {
                            showingTimer.toggle()
                        } label: {
                            Label(
                                showingTimer ? "Hide Timer" : "Study Timer",
                                systemImage: "timer"
                            )
                        }
                    }

                    Section("Document") {
                        Button {
                            if splitNoteID != nil {
                                splitNoteID = nil
                            } else {
                                showingSplitPickerSheet = true
                            }
                        } label: {
                            Label(
                                splitNoteID == nil ? "Split Screen..." : "Close Split Screen",
                                systemImage: "rectangle.split.2x1"
                            )
                        }

                        Button {
                            renameText = note?.title ?? ""
                            showingRenameAlert = true
                        } label: {
                            Label("Rename Note", systemImage: "pencil")
                        }

                        Button {
                            exportCurrentPDF()
                        } label: {
                            Label("Export as PDF", systemImage: "square.and.arrow.up")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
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
                store.refreshThumbnail(for: noteID, firstPage: first)
            }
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
        .fileImporter(
            isPresented: $showingPDFAppendImporter,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                let accessed = url.startAccessingSecurityScopedResource()
                defer {
                    if accessed { url.stopAccessingSecurityScopedResource() }
                }
                let previousCount = pages.count
                if let updated = store.appendPDF(from: url, to: noteID) {
                    pages = updated
                    if updated.count > previousCount {
                        scrollToPageIndex = previousCount
                    }
                }
            }
        }
        .sheet(isPresented: $showingPagesSheet) {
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
        }
        .sheet(isPresented: $showingOutlineSearchSheet) {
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
        }
        .sheet(isPresented: $showingTemplateSheet) {
            TemplatePickerSheet(
                selectedTemplate: currentTemplate(),
                selectedTheme: currentTheme()
            ) { tpl, thm in
                applyTemplateToActivePage(template: tpl, theme: thm)
            }
        }
        .sheet(isPresented: $showingSplitPickerSheet) {
            SplitDocumentPickerSheet(store: store, excludingNoteID: noteID) { pickedID in
                splitNoteID = pickedID
            }
        }
        .sheet(isPresented: $showingShareSheet) {
            if let exportedPDFURL {
                ActivityShareSheet(items: [exportedPDFURL])
            }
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
            Text("This clears all ink, vector lines, revealers, text boxes, and images on page \(activePageIndex + 1). You can undo immediately afterward.")
        }
    }

    private func toggleBookmarkOnActivePage() {
        guard pages.indices.contains(activePageIndex) else { return }
        pages[activePageIndex].isBookmarked.toggle()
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

    private func applyTemplateToActivePage(template: PaperTemplate, theme: PaperTheme) {
        guard pages.indices.contains(activePageIndex) else { return }
        pages[activePageIndex].kind = .note(template: template, theme: theme)
        store.savePages(pages, for: noteID)
    }

    private func addBlankPageAtEnd() {
        let size = pages.last?.size ?? PageOrientation.portrait.pageSize
        let page = NotePage(
            kind: .note(template: currentTemplate(), theme: currentTheme()),
            width: size.width,
            height: size.height
        )
        pages.append(page)
        store.savePages(pages, for: noteID)
        scrollToPageIndex = pages.count - 1
    }

    private func exportCurrentPDF() {
        guard let note else { return }
        if let url = PDFExporter.exportPDF(note: note, pages: pages, store: store) {
            exportedPDFURL = url
            showingShareSheet = true
        }
    }

    private static func loadDockState() -> ToolDockState {
        guard let data = UserDefaults.standard.data(forKey: dockDefaultsKey),
              let state = try? JSONDecoder().decode(ToolDockState.self, from: data) else {
            return ToolDockState()
        }
        return state
    }

    private static func saveDockState(_ state: ToolDockState) {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: dockDefaultsKey)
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
    @State private var localFingerDrawing: Bool = false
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
                    Image(systemName: "hand.draw").tag(EditorToolMode.pan)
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

private struct TemplatePickerSheet: View {
    @State var selectedTemplate: PaperTemplate
    @State var selectedTheme: PaperTheme
    let onApply: (PaperTemplate, PaperTheme) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Paper Template") {
                    Picker("Template", selection: $selectedTemplate) {
                        ForEach(PaperTemplate.allCases) { tpl in
                            Label(tpl.displayName, systemImage: tpl.systemImage).tag(tpl)
                        }
                    }
                    .pickerStyle(.inline)
                }

                Section("Paper Theme") {
                    Picker("Theme", selection: $selectedTheme) {
                        ForEach(PaperTheme.allCases) { theme in
                            HStack {
                                Circle()
                                    .fill(Color(UIColor(hex: theme.backgroundHex)))
                                    .frame(width: 18, height: 18)
                                    .overlay(Circle().stroke(Color.secondary.opacity(0.4)))
                                Text(theme.displayName)
                            }
                            .tag(theme)
                        }
                    }
                    .pickerStyle(.inline)
                }
            }
            .navigationTitle("Page Style")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(selectedTemplate, selectedTheme)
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
