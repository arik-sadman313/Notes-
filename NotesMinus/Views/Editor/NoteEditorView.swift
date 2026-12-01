import SwiftUI
import PhotosUI

struct NoteEditorView: View {
    let noteID: UUID
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var pages: [NotePage] = []
    @State private var activePageIndex: Int = 0
    @State private var toolMode: EditorToolMode = .draw
    @State private var allowsFingerDrawing: Bool = true
    @State private var isToolPickerVisible: Bool = true
    @State private var isRulerActive: Bool = false
    @State private var isDockCollapsed: Bool = false
    @State private var dockState: ToolDockState = Self.loadDockState()
    @State private var lastWritingSlotID: UUID?

    @State private var canUndo: Bool = false
    @State private var canRedo: Bool = false
    @State private var scrollToPageIndex: Int?

    // Modals & Overlays
    @State private var showingPagesSheet = false
    @State private var showingOutlineSearchSheet = false
    @State private var showingTemplateSheet = false
    @State private var showingSplitPickerSheet = false
    @State private var showingRenameAlert = false
    @State private var renameText = ""
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var exportedPDFURL: URL?
    @State private var showingShareSheet = false

    // Study Widgets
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

    private var activePageIsBookmarked: Bool {
        guard activePageIndex >= 0, activePageIndex < pages.count else { return false }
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
                    isToolPickerVisible: $isToolPickerVisible,
                    dockState: $dockState,
                    isRulerActive: $isRulerActive,
                    canUndo: $canUndo,
                    canRedo: $canRedo,
                    scrollToPageIndex: $scrollToPageIndex,
                    store: store,
                    commandProxy: commandProxy,
                    onRequestReturnToPen: returnToPreviousPenIfNeeded
                )
                .ignoresSafeArea(.container, edges: .bottom)

                if let splitID = splitNoteID {
                    Divider()
                    SplitSecondaryPaneView(
                        noteID: splitID,
                        toolMode: $toolMode,
                        allowsFingerDrawing: $allowsFingerDrawing,
                        dockState: $dockState,
                        isRulerActive: $isRulerActive,
                        onClose: { splitNoteID = nil }
                    )
                }
            }

            // Floating Study Overlays (Top-Right stack)
            VStack(alignment: .trailing, spacing: 10) {
                HStack {
                    Spacer()
                    if showingScratchpad {
                        ScratchpadOverlayView(isPresented: $showingScratchpad)
                    }
                    if showingCalculator {
                        CalculatorOverlayView(isPresented: $showingCalculator)
                    }
                    if showingTimer {
                        TimerOverlayView(isPresented: $showingTimer)
                    }
                    if showingAudioBar {
                        AudioBarOverlayView(
                            noteID: noteID,
                            store: store,
                            audio: audioManager,
                            recordings: $recordings,
                            isPresented: $showingAudioBar
                        )
                    }
                }
                .padding(.top, 12)
                .padding(.trailing, 14)
                Spacer()
            }

            // Bottom Page Counter + Floating Tool Dock
            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    if !pages.isEmpty {
                        HStack(spacing: 6) {
                            Text("Page \(activePageIndex + 1)/\(pages.count)")
                                .font(.caption.monospacedDigit())
                            if activePageIsBookmarked {
                                Image(systemName: "bookmark.fill")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                            if audioManager.isRecording {
                                Circle()
                                    .fill(.red)
                                    .frame(width: 8, height: 8)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule())
                        .allowsHitTesting(false)
                    }

                    Spacer()
                }
                .padding(.horizontal, 14)

                if toolMode == .draw && !dockState.useSystemToolPicker {
                    FloatingToolDock(
                        dockState: $dockState,
                        isRulerActive: $isRulerActive,
                        isCollapsed: $isDockCollapsed
                    )
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                }
            }
        }
        .navigationBarBackButtonHidden(true)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 10) {
                    Button {
                        dismiss()
                    } label: {
                        Label("Library", systemImage: "chevron.left")
                    }

                    Button {
                        renameText = note?.title ?? ""
                        showingRenameAlert = true
                    } label: {
                        Text(note?.title ?? "Note")
                            .font(.headline)
                            .lineLimit(1)
                            .foregroundStyle(.primary)
                    }
                }
            }

            ToolbarItem(placement: .principal) {
                Picker("Mode", selection: $toolMode) {
                    ForEach(EditorToolMode.allCases) { mode in
                        Label(mode.label, systemImage: mode.systemImage).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    commandProxy.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .disabled(!canUndo)

                Button {
                    commandProxy.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .disabled(!canRedo)

                Button {
                    toggleBookmarkOnActivePage()
                } label: {
                    Image(systemName: activePageIsBookmarked ? "bookmark.fill" : "bookmark")
                        .foregroundStyle(activePageIsBookmarked ? .orange : .primary)
                }

                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    Image(systemName: "photo.badge.plus")
                }

                Button {
                    showingOutlineSearchSheet = true
                } label: {
                    Image(systemName: "text.magnifyingglass")
                }

                Button {
                    showingPagesSheet = true
                } label: {
                    Image(systemName: "square.grid.2x2")
                }

                Menu {
                    Section("Study Widgets") {
                        Button {
                            showingAudioBar.toggle()
                        } label: {
                            Label("Voice Recording (\(recordings.count))", systemImage: "mic")
                        }
                        Button {
                            showingScratchpad.toggle()
                        } label: {
                            Label("Draft Scratchpad", systemImage: "scribble.variable")
                        }
                        Button {
                            showingCalculator.toggle()
                        } label: {
                            Label("Calculator", systemImage: "plus.forwardslash.minus")
                        }
                        Button {
                            showingTimer.toggle()
                        } label: {
                            Label("Study Timer", systemImage: "timer")
                        }
                    }

                    Section("Workspace") {
                        if splitNoteID == nil {
                            Button {
                                showingSplitPickerSheet = true
                            } label: {
                                Label("Split Screen", systemImage: "rectangle.split.2x1")
                            }
                        } else {
                            Button {
                                splitNoteID = nil
                            } label: {
                                Label("Close Split Screen", systemImage: "rectangle")
                            }
                        }
                    }

                    Section("Pen & Page") {
                        if toolMode == .draw {
                            if dockState.useSystemToolPicker {
                                Toggle(isOn: $isToolPickerVisible) {
                                    Label("Show System Ink Palette", systemImage: "paintpalette")
                                }
                            }
                            Toggle(isOn: $dockState.useSystemToolPicker) {
                                Label("Use Apple System Tool Picker", systemImage: "pencil.and.outline")
                            }
                            Toggle(isOn: $isRulerActive) {
                                Label("Show Ruler", systemImage: "ruler")
                            }
                        }

                        Toggle(isOn: $allowsFingerDrawing) {
                            Label("Draw with Finger", systemImage: "hand.point.up.left")
                        }

                        if activePageIsNote {
                            Button {
                                showingTemplateSheet = true
                            } label: {
                                Label("Page Template", systemImage: "doc.richtext")
                            }
                        }

                        Button {
                            addBlankPageAtEnd()
                        } label: {
                            Label("Add Page at End", systemImage: "doc.badge.plus")
                        }

                        if hasCustomStrokesOnActivePage {
                            Button(role: .destructive) {
                                clearCustomStrokesOnActivePage()
                            } label: {
                                Label("Clear Custom Lines on Page", systemImage: "trash")
                            }
                        }
                    }

                    Divider()

                    Button {
                        exportCurrentPDF()
                    } label: {
                        Label("Export Annotated PDF", systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onAppear {
            pages = store.loadPages(for: noteID)
            recordings = store.loadRecordings(for: noteID)
            if dockState.selectedSlot.kind.isInkingPen {
                lastWritingSlotID = dockState.selectedSlotID
            }
            audioManager.onRecordingCompleted = { url, duration in
                let item = AudioRecordingItem(
                    filename: url.lastPathComponent,
                    title: "Recording \(recordings.count + 1)",
                    duration: duration
                )
                recordings.insert(item, at: 0)
                store.saveRecordings(recordings, for: noteID)
            }
        }
        .onDisappear {
            if audioManager.isRecording {
                audioManager.stopRecording()
            }
            audioManager.stopPlayback()
        }
        .onChange(of: dockState) { _, newValue in
            Self.saveDockState(newValue)
            if newValue.selectedSlot.kind.isInkingPen {
                lastWritingSlotID = newValue.selectedSlotID
            }
        }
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
        .sheet(isPresented: $showingPagesSheet) {
            if let note {
                PageThumbnailsView(
                    note: note,
                    pages: $pages,
                    activePageIndex: $activePageIndex,
                    store: store
                ) { selectedIndex in
                    scrollToPageIndex = selectedIndex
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
                ) { selectedIndex in
                    scrollToPageIndex = selectedIndex
                }
            }
        }
        .sheet(isPresented: $showingTemplateSheet) {
            TemplatePickerSheet(
                currentTemplate: activePageTemplate,
                currentTheme: activePageTheme
            ) { newTemplate, newTheme in
                applyTemplateToActivePage(template: newTemplate, theme: newTheme)
            }
        }
        .sheet(isPresented: $showingSplitPickerSheet) {
            SplitDocumentPickerSheet(
                currentNoteID: noteID,
                notes: store.index.notes.filter { !$0.isTrashed && $0.documentKind == .notebook && !$0.isLocked }
            ) { chosenID in
                splitNoteID = chosenID
            }
        }
        .sheet(isPresented: $showingShareSheet) {
            if let exportedPDFURL {
                ActivityShareSheet(items: [exportedPDFURL])
            }
        }
        .alert("Rename Note", isPresented: $showingRenameAlert) {
            TextField("Title", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                store.renameNote(id: noteID, newTitle: renameText)
            }
        }
    }

    private func toggleBookmarkOnActivePage() {
        guard activePageIndex >= 0, activePageIndex < pages.count else { return }
        pages[activePageIndex].isBookmarked.toggle()
        store.savePages(pages, for: noteID)
    }

    private func returnToPreviousPenIfNeeded() {
        guard dockState.returnToPenAfterEraser,
              dockState.selectedSlot.kind.isEraser,
              let targetID = lastWritingSlotID,
              dockState.slots.contains(where: { $0.id == targetID }) else { return }
        dockState.selectedSlotID = targetID
    }

    private var hasCustomStrokesOnActivePage: Bool {
        guard activePageIndex >= 0, activePageIndex < pages.count else { return false }
        return !pages[activePageIndex].customStrokes.isEmpty || !pages[activePageIndex].revealers.isEmpty
    }

    private func clearCustomStrokesOnActivePage() {
        guard activePageIndex >= 0, activePageIndex < pages.count else { return }
        pages[activePageIndex].customStrokes.removeAll()
        pages[activePageIndex].revealers.removeAll()
        store.savePages(pages, for: noteID)
    }

    private var activePageIsNote: Bool {
        guard activePageIndex >= 0, activePageIndex < pages.count else { return false }
        if case .note = pages[activePageIndex].kind { return true }
        return false
    }

    private var activePageTemplate: PaperTemplate {
        guard activePageIndex >= 0, activePageIndex < pages.count,
              case .note(let template, _) = pages[activePageIndex].kind else {
            return .lined
        }
        return template
    }

    private var activePageTheme: PaperTheme {
        guard activePageIndex >= 0, activePageIndex < pages.count,
              case .note(_, let theme) = pages[activePageIndex].kind else {
            return .white
        }
        return theme
    }

    private func applyTemplateToActivePage(template: PaperTemplate, theme: PaperTheme) {
        guard activePageIndex >= 0, activePageIndex < pages.count else { return }
        guard case .note = pages[activePageIndex].kind else { return }
        pages[activePageIndex].kind = .note(template: template, theme: theme)
        store.savePages(pages, for: noteID)
    }

    private func addBlankPageAtEnd() {
        let ref = pages.last
        let size = ref?.size ?? PageOrientation.portrait.pageSize
        let template = note?.defaultTemplate ?? .lined
        let theme = note?.defaultTheme ?? .white
        let newPage = NotePage(kind: .note(template: template, theme: theme), width: size.width, height: size.height)
        pages.append(newPage)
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
              let decoded = try? JSONDecoder().decode(ToolDockState.self, from: data),
              !decoded.slots.isEmpty else {
            return ToolDockState()
        }
        return decoded
    }

    private static func saveDockState(_ state: ToolDockState) {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: dockDefaultsKey)
        }
    }
}

// MARK: - Split Screen Secondary Pane & Picker

private struct SplitSecondaryPaneView: View {
    let noteID: UUID
    @Binding var toolMode: EditorToolMode
    @Binding var allowsFingerDrawing: Bool
    @Binding var dockState: ToolDockState
    @Binding var isRulerActive: Bool
    let onClose: () -> Void

    @EnvironmentObject private var store: LibraryStore
    @State private var pages: [NotePage] = []
    @State private var activePageIndex: Int = 0
    @State private var isToolPickerVisible: Bool = false
    @State private var canUndo = false
    @State private var canRedo = false
    @State private var scrollToPageIndex: Int?
    @State private var proxy = CanvasCommandProxy()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(store.metadata(for: noteID)?.title ?? "Split View")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                if !pages.isEmpty {
                    Text("p.\(activePageIndex + 1)/\(pages.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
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
                allowsFingerDrawing: $allowsFingerDrawing,
                isToolPickerVisible: $isToolPickerVisible,
                dockState: $dockState,
                isRulerActive: $isRulerActive,
                canUndo: $canUndo,
                canRedo: $canRedo,
                scrollToPageIndex: $scrollToPageIndex,
                store: store,
                commandProxy: proxy,
                onRequestReturnToPen: {}
            )
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .onAppear {
            pages = store.loadPages(for: noteID)
        }
    }
}

private struct SplitDocumentPickerSheet: View {
    let currentNoteID: UUID
    let notes: [NoteMetadata]
    let onPick: (UUID) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let selfNote = notes.first(where: { $0.id == currentNoteID }) {
                    Section("Same Document (Side-by-Side)") {
                        Button {
                            onPick(selfNote.id)
                            dismiss()
                        } label: {
                            Label("\(selfNote.title) (Compare Pages)", systemImage: "doc.on.doc")
                        }
                    }
                }

                Section("Other Notebooks & PDFs") {
                    ForEach(notes.filter { $0.id != currentNoteID }) { item in
                        Button {
                            onPick(item.id)
                            dismiss()
                        } label: {
                            Label(item.title, systemImage: item.hasPDF ? "doc.richtext" : "note.text")
                        }
                    }
                }
            }
            .navigationTitle("Open in Split Screen")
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

    init(
        currentTemplate: PaperTemplate,
        currentTheme: PaperTheme,
        onApply: @escaping (PaperTemplate, PaperTheme) -> Void
    ) {
        _selectedTemplate = State(initialValue: currentTemplate)
        _selectedTheme = State(initialValue: currentTheme)
        self.onApply = onApply
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Paper Pattern") {
                    ForEach(PaperTemplate.allCases) { template in
                        HStack {
                            Label(template.displayName, systemImage: template.systemImage)
                            Spacer()
                            if template == selectedTemplate {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { selectedTemplate = template }
                    }
                }

                Section("Paper Color") {
                    Picker("Color", selection: $selectedTheme) {
                        ForEach(PaperTheme.allCases) { theme in
                            Text(theme.displayName).tag(theme)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("Page Template")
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
