import Foundation
import UIKit
import PDFKit
import PencilKit

extension Notification.Name {
    static let notesMinusPagesDidChange = Notification.Name("NotesMinus.PagesDidChange")
    static let notesMinusDrawingDidChange = Notification.Name("NotesMinus.DrawingDidChange")
}

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var index: LibraryIndex = LibraryIndex()
    @Published private(set) var flashcardDecks: [FlashcardDeck] = []
    @Published var preferences: AppPreferences = AppPreferences.load() {
        didSet { preferences.save() }
    }
    @Published var lastErrorMessage: String?

    private let fileManager = FileManager.default
    private var pendingThumbnailTasks: [UUID: Task<Void, Never>] = [:]
    private var pendingIndexSaveTask: Task<Void, Never>?
    private var lastPublishedDrawingModified: [UUID: Date] = [:]
    private var pdfDocCache: [String: PDFDocument] = [:]
    private var lifecycleObservers: [NSObjectProtocol] = []

    private let encoder: JSONEncoder = {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }()
    private let decoder: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }()

    private lazy var rootDirectory: URL = {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("NotesMinusLibrary", isDirectory: true)
    }()

    private var indexURL: URL {
        rootDirectory.appendingPathComponent("library.json")
    }

    private var flashcardsURL: URL {
        rootDirectory.appendingPathComponent("flashcards.json")
    }

    private var notebooksDirectory: URL {
        rootDirectory.appendingPathComponent("Notebooks", isDirectory: true)
    }

    init() {
        ensureDirectories()
        loadIndex()
        loadFlashcardDecks()
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
            let obs = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.flushIndexNowIfNeeded()
                }
            }
            lifecycleObservers.append(obs)
        }
    }

    deinit {
        for obs in lifecycleObservers {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    // MARK: - Directory & Persistence

    private func ensureDirectories() {
        try? fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: notebooksDirectory, withIntermediateDirectories: true)
    }

    func notebookDirectory(for noteID: UUID) -> URL {
        notebooksDirectory.appendingPathComponent("\(noteID.uuidString).notesminus", isDirectory: true)
    }

    func assetsDirectory(for noteID: UUID) -> URL {
        notebookDirectory(for: noteID).appendingPathComponent("assets", isDirectory: true)
    }

    func audioDirectory(for noteID: UUID) -> URL {
        notebookDirectory(for: noteID).appendingPathComponent("audio", isDirectory: true)
    }

    func thumbnailURL(for noteID: UUID) -> URL {
        notebookDirectory(for: noteID).appendingPathComponent("thumbnail.png")
    }

    private func pagesURL(for noteID: UUID) -> URL {
        notebookDirectory(for: noteID).appendingPathComponent("pages.json")
    }

    private func mindMapURL(for noteID: UUID) -> URL {
        notebookDirectory(for: noteID).appendingPathComponent("mindmap.json")
    }

    private func recordingsURL(for noteID: UUID) -> URL {
        notebookDirectory(for: noteID).appendingPathComponent("recordings.json")
    }

    private func loadIndex() {
        guard fileManager.fileExists(atPath: indexURL.path) else {
            index = LibraryIndex()
            saveIndexNow()
            return
        }
        do {
            let data = try Data(contentsOf: indexURL)
            index = try decoder.decode(LibraryIndex.self, from: data)
        } catch {
            lastErrorMessage = "Failed to load library index: \(error.localizedDescription)"
        }
    }

    private func saveIndexNow() {
        pendingIndexSaveTask?.cancel()
        pendingIndexSaveTask = nil
        do {
            let data = try encoder.encode(index)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            lastErrorMessage = "Failed to save library index: \(error.localizedDescription)"
        }
    }

    private func scheduleIndexSave() {
        pendingIndexSaveTask?.cancel()
        pendingIndexSaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.saveIndexNow()
        }
    }

    func flushIndexNowIfNeeded() {
        if pendingIndexSaveTask != nil {
            saveIndexNow()
        }
    }

    private func loadFlashcardDecks() {
        guard fileManager.fileExists(atPath: flashcardsURL.path) else {
            flashcardDecks = []
            return
        }
        if let data = try? Data(contentsOf: flashcardsURL),
           let decoded = try? decoder.decode([FlashcardDeck].self, from: data) {
            flashcardDecks = decoded
        }
    }

    private func saveFlashcardDecks() {
        if let data = try? encoder.encode(flashcardDecks) {
            try? data.write(to: flashcardsURL, options: .atomic)
        }
    }

    // MARK: - Queries

    func filteredNotes(filter: LibraryFilter, searchText: String, sort: SortOption) -> [NoteMetadata] {
        var result = index.notes.filter { note in
            switch filter {
            case .trash:
                return note.isTrashed
            case .all:
                return !note.isTrashed
            case .favorites:
                return !note.isTrashed && note.isFavorite
            case .pdfs:
                return !note.isTrashed && note.hasPDF
            case .mindMaps:
                return !note.isTrashed && note.documentKind == .mindMap
            case .flashcards:
                return false
            case .folder(let folderID):
                return !note.isTrashed && note.folderID == folderID
            }
        }

        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            result = result.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
        }

        switch sort {
        case .modifiedDesc:
            result.sort { $0.modifiedAt > $1.modifiedAt }
        case .createdDesc:
            result.sort { $0.createdAt > $1.createdAt }
        case .titleAsc:
            result.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }

        return result
    }

    func noteCount(for folderID: UUID) -> Int {
        index.notes.filter { !$0.isTrashed && $0.folderID == folderID }.count
    }

    var trashCount: Int {
        index.notes.filter(\.isTrashed).count
    }

    // MARK: - Folder Operations

    @discardableResult
    func createFolder(name: String, colorHex: String = "#007AFF") -> Folder {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = Folder(name: trimmed.isEmpty ? "Untitled Folder" : trimmed, colorHex: colorHex)
        index.folders.append(folder)
        saveIndexNow()
        return folder
    }

    func renameFolder(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = index.folders.firstIndex(where: { $0.id == id }) else { return }
        index.folders[idx].name = trimmed
        saveIndexNow()
    }

    func updateFolderColor(id: UUID, colorHex: String) {
        guard let idx = index.folders.firstIndex(where: { $0.id == id }) else { return }
        index.folders[idx].colorHex = colorHex
        saveIndexNow()
    }

    func deleteFolder(id: UUID) {
        index.folders.removeAll { $0.id == id }
        for i in index.notes.indices where index.notes[i].folderID == id {
            index.notes[i].folderID = nil
        }
        saveIndexNow()
    }

    // MARK: - Note, Mind Map & PDF Creation

    @discardableResult
    func createNote(
        title: String,
        folderID: UUID? = nil,
        template: PaperTemplate? = nil,
        theme: PaperTheme? = nil,
        orientation: PageOrientation? = nil,
        coverStyle: CoverStyle? = nil
    ) -> NoteMetadata {
        let chosenTemplate = template ?? preferences.defaultTemplate
        let chosenTheme = theme ?? preferences.defaultTheme
        let chosenOrientation = orientation ?? preferences.defaultOrientation
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = NoteMetadata(
            title: trimmed.isEmpty ? "Untitled Note" : trimmed,
            folderID: folderID,
            hasPDF: false,
            pageCount: 1,
            defaultTemplate: chosenTemplate,
            defaultTheme: chosenTheme,
            documentKind: .notebook,
            coverStyle: coverStyle
        )
        let dir = notebookDirectory(for: note.id)
        let assets = assetsDirectory(for: note.id)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: assets, withIntermediateDirectories: true)

        let size = chosenOrientation.pageSize
        let firstPage = NotePage(
            kind: .note(template: chosenTemplate, theme: chosenTheme),
            width: size.width,
            height: size.height
        )
        savePages([firstPage], for: note.id, broadcast: false)
        generateThumbnail(for: note.id, firstPage: firstPage)

        index.notes.insert(note, at: 0)
        saveIndexNow()
        return note
    }

    @discardableResult
    func createMindMap(title: String, folderID: UUID? = nil) -> NoteMetadata {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmed.isEmpty ? "Untitled Mind Map" : trimmed
        let note = NoteMetadata(
            title: finalTitle,
            folderID: folderID,
            hasPDF: false,
            pageCount: 1,
            defaultTemplate: .blank,
            defaultTheme: .white,
            documentKind: .mindMap
        )
        let dir = notebookDirectory(for: note.id)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        saveMindMap(MindMapNode.starter(title: finalTitle), for: note.id)

        index.notes.insert(note, at: 0)
        saveIndexNow()
        return note
    }

    private func copyExternalPDF(_ externalURL: URL, to destPDF: URL) throws {
        var coordError: NSError?
        var copyErr: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: externalURL, options: .withoutChanges, error: &coordError) { coordURL in
            do {
                if fileManager.fileExists(atPath: destPDF.path) {
                    try fileManager.removeItem(at: destPDF)
                }
                try fileManager.copyItem(at: coordURL, to: destPDF)
            } catch {
                copyErr = error
            }
        }
        if coordError != nil || copyErr != nil || !fileManager.fileExists(atPath: destPDF.path) {
            let data = try Data(contentsOf: externalURL)
            try data.write(to: destPDF, options: .atomic)
        }
    }

    @discardableResult
    func importPDF(from externalURL: URL, folderID: UUID? = nil) -> NoteMetadata? {
        let didAccess = externalURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                externalURL.stopAccessingSecurityScopedResource()
            }
        }

        let noteID = UUID()
        let dir = notebookDirectory(for: noteID)
        let assets = assetsDirectory(for: noteID)
        do {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: assets, withIntermediateDirectories: true)
            let pdfFilename = "source.pdf"
            let destPDF = dir.appendingPathComponent(pdfFilename)
            try copyExternalPDF(externalURL, to: destPDF)

            guard let pdfDoc = PDFDocument(url: destPDF), pdfDoc.pageCount > 0 else {
                try? fileManager.removeItem(at: dir)
                lastErrorMessage = "Could not read any pages from the selected PDF."
                return nil
            }
            pdfDocCache["\(noteID.uuidString)/\(pdfFilename)"] = pdfDoc

            var pages: [NotePage] = []
            pages.reserveCapacity(pdfDoc.pageCount)
            for idx in 0..<pdfDoc.pageCount {
                guard let pdfPage = pdfDoc.page(at: idx) else { continue }
                let size = normalizedPageSize(for: pdfPage)
                pages.append(
                    NotePage(
                        kind: .pdf(pdfFilename: pdfFilename, pageIndex: idx),
                        width: size.width,
                        height: size.height
                    )
                )
            }

            guard !pages.isEmpty else {
                try? fileManager.removeItem(at: dir)
                lastErrorMessage = "The selected PDF has no readable pages."
                return nil
            }

            let rawTitle = externalURL.deletingPathExtension().lastPathComponent
            let note = NoteMetadata(
                id: noteID,
                title: rawTitle.isEmpty ? "Imported PDF" : rawTitle,
                folderID: folderID,
                hasPDF: true,
                pageCount: pages.count,
                defaultTemplate: preferences.defaultTemplate,
                defaultTheme: preferences.defaultTheme,
                documentKind: .notebook
            )

            savePages(pages, for: noteID, broadcast: false)
            generateThumbnail(for: noteID, firstPage: pages[0])

            index.notes.insert(note, at: 0)
            saveIndexNow()
            return note
        } catch {
            try? fileManager.removeItem(at: dir)
            lastErrorMessage = "Failed to import PDF: \(error.localizedDescription)"
            return nil
        }
    }

    /// Appends all pages of an external PDF onto the end of an existing notebook.
    func appendPDF(from externalURL: URL, to noteID: UUID) -> [NotePage]? {
        let didAccess = externalURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                externalURL.stopAccessingSecurityScopedResource()
            }
        }

        let dir = notebookDirectory(for: noteID)
        let pdfFilename = "extra_\(UUID().uuidString.prefix(8)).pdf"
        let destPDF = dir.appendingPathComponent(pdfFilename)
        do {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            try copyExternalPDF(externalURL, to: destPDF)

            guard let pdfDoc = PDFDocument(url: destPDF), pdfDoc.pageCount > 0 else {
                try? fileManager.removeItem(at: destPDF)
                lastErrorMessage = "Could not read pages from the selected PDF."
                return nil
            }
            pdfDocCache["\(noteID.uuidString)/\(pdfFilename)"] = pdfDoc

            var pages = loadPages(for: noteID)
            for idx in 0..<pdfDoc.pageCount {
                guard let pdfPage = pdfDoc.page(at: idx) else { continue }
                let size = normalizedPageSize(for: pdfPage)
                pages.append(NotePage(kind: .pdf(pdfFilename: pdfFilename, pageIndex: idx), width: size.width, height: size.height))
            }
            if let idx = index.notes.firstIndex(where: { $0.id == noteID }) {
                index.notes[idx].hasPDF = true
                index.notes[idx].modifiedAt = Date()
            }
            savePages(pages, for: noteID)
            return pages
        } catch {
            try? fileManager.removeItem(at: destPDF)
            lastErrorMessage = "Failed to insert PDF pages: \(error.localizedDescription)"
            return nil
        }
    }

    private func normalizedPageSize(for pdfPage: PDFPage) -> CGSize {
        let rawBounds = pdfPage.bounds(for: .cropBox)
        let isRotated = (pdfPage.rotation % 180) != 0
        let visualW = max(1, isRotated ? rawBounds.height : rawBounds.width)
        let visualH = max(1, isRotated ? rawBounds.width : rawBounds.height)
        let targetWidth: CGFloat = 768
        let targetHeight = (visualH / visualW) * targetWidth
        return CGSize(width: targetWidth, height: max(200, targetHeight))
    }

    // MARK: - Note Metadata & Trash Mutations

    func metadata(for noteID: UUID) -> NoteMetadata? {
        index.notes.first { $0.id == noteID }
    }

    func renameNote(id: UUID, newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = index.notes.firstIndex(where: { $0.id == id }) else { return }
        index.notes[idx].title = trimmed
        index.notes[idx].modifiedAt = Date()
        saveIndexNow()
    }

    func toggleFavorite(id: UUID) {
        guard let idx = index.notes.firstIndex(where: { $0.id == id }) else { return }
        index.notes[idx].isFavorite.toggle()
        saveIndexNow()
    }

    func setCover(_ cover: CoverStyle?, for noteID: UUID) {
        guard let idx = index.notes.firstIndex(where: { $0.id == noteID }) else { return }
        index.notes[idx].coverStyle = cover
        index.notes[idx].modifiedAt = Date()
        saveIndexNow()
    }

    func setLocked(_ locked: Bool, for noteID: UUID) {
        guard let idx = index.notes.firstIndex(where: { $0.id == noteID }) else { return }
        index.notes[idx].isLocked = locked
        saveIndexNow()
    }

    func moveNote(id: UUID, toFolder folderID: UUID?) {
        guard let idx = index.notes.firstIndex(where: { $0.id == id }) else { return }
        index.notes[idx].folderID = folderID
        index.notes[idx].modifiedAt = Date()
        saveIndexNow()
    }

    func moveToTrash(id: UUID) {
        guard let idx = index.notes.firstIndex(where: { $0.id == id }) else { return }
        index.notes[idx].isTrashed = true
        index.notes[idx].trashedAt = Date()
        saveIndexNow()
    }

    func restoreFromTrash(id: UUID) {
        guard let idx = index.notes.firstIndex(where: { $0.id == id }) else { return }
        index.notes[idx].isTrashed = false
        index.notes[idx].trashedAt = nil
        saveIndexNow()
    }

    func restoreAllTrash() {
        for idx in index.notes.indices where index.notes[idx].isTrashed {
            index.notes[idx].isTrashed = false
            index.notes[idx].trashedAt = nil
        }
        saveIndexNow()
    }

    func emptyTrash() {
        let trashedIDs = index.notes.filter(\.isTrashed).map(\.id)
        for id in trashedIDs {
            try? fileManager.removeItem(at: notebookDirectory(for: id))
        }
        index.notes.removeAll { $0.isTrashed }
        saveIndexNow()
    }

    func permanentlyDeleteNote(id: UUID) {
        index.notes.removeAll { $0.id == id }
        try? fileManager.removeItem(at: notebookDirectory(for: id))
        saveIndexNow()
    }

    @discardableResult
    func duplicateNote(id: UUID) -> NoteMetadata? {
        guard let source = metadata(for: id) else { return nil }
        let copyID = UUID()
        let srcDir = notebookDirectory(for: id)
        let dstDir = notebookDirectory(for: copyID)
        do {
            try fileManager.copyItem(at: srcDir, to: dstDir)
            let now = Date()
            let copy = NoteMetadata(
                id: copyID,
                title: "\(source.title) Copy",
                folderID: source.folderID,
                isFavorite: false,
                hasPDF: source.hasPDF,
                pageCount: source.pageCount,
                defaultTemplate: source.defaultTemplate,
                defaultTheme: source.defaultTheme,
                documentKind: source.documentKind,
                coverStyle: source.coverStyle,
                isLocked: false,
                isTrashed: false,
                createdAt: now,
                modifiedAt: now
            )
            index.notes.insert(copy, at: 0)
            saveIndexNow()
            return copy
        } catch {
            lastErrorMessage = "Failed to duplicate note: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: - Pages, Drawings, Mind Maps, Audio & Assets

    func loadPages(for noteID: UUID) -> [NotePage] {
        let url = pagesURL(for: noteID)
        guard fileManager.fileExists(atPath: url.path) else { return [] }
        do {
            let data = try Data(contentsOf: url)
            return try decoder.decode([NotePage].self, from: data)
        } catch {
            lastErrorMessage = "Failed to load pages: \(error.localizedDescription)"
            return []
        }
    }

    func savePages(_ pages: [NotePage], for noteID: UUID, broadcast: Bool = true) {
        do {
            let data = try encoder.encode(pages)
            try data.write(to: pagesURL(for: noteID), options: .atomic)
            if let idx = index.notes.firstIndex(where: { $0.id == noteID }) {
                index.notes[idx].pageCount = pages.count
                index.notes[idx].modifiedAt = Date()
                scheduleIndexSave()
            }
            if let first = pages.first {
                scheduleThumbnailRefresh(for: noteID, firstPage: first)
            }
            if broadcast {
                NotificationCenter.default.post(name: .notesMinusPagesDidChange, object: noteID)
            }
        } catch {
            lastErrorMessage = "Failed to save pages: \(error.localizedDescription)"
        }
    }

    func loadDrawing(for page: NotePage, in noteID: UUID) -> PKDrawing {
        let url = notebookDirectory(for: noteID).appendingPathComponent(page.drawingFilename)
        guard let data = try? Data(contentsOf: url),
              let drawing = try? PKDrawing(data: data) else {
            return PKDrawing()
        }
        return drawing
    }

    func saveDrawing(_ drawing: PKDrawing, for page: NotePage, in noteID: UUID, broadcast: Bool = true) {
        let url = notebookDirectory(for: noteID).appendingPathComponent(page.drawingFilename)
        do {
            try drawing.dataRepresentation().write(to: url, options: .atomic)
            let now = Date()
            if let last = lastPublishedDrawingModified[noteID], now.timeIntervalSince(last) < 20 {
                // Skip frequent @Published index updates mid-session so SwiftUI doesn't re-render the active canvas after every stroke
            } else if let idx = index.notes.firstIndex(where: { $0.id == noteID }) {
                lastPublishedDrawingModified[noteID] = now
                index.notes[idx].modifiedAt = now
                scheduleIndexSave()
            }
            if broadcast {
                NotificationCenter.default.post(name: .notesMinusDrawingDidChange, object: page.id)
            }
        } catch {
            lastErrorMessage = "Failed to save drawing: \(error.localizedDescription)"
        }
    }

    func loadMindMap(for noteID: UUID) -> MindMapNode {
        let url = mindMapURL(for: noteID)
        if let data = try? Data(contentsOf: url),
           let root = try? decoder.decode(MindMapNode.self, from: data) {
            return root
        }
        let title = metadata(for: noteID)?.title ?? "Mind Map"
        return MindMapNode.starter(title: title)
    }

    func saveMindMap(_ root: MindMapNode, for noteID: UUID) {
        if let data = try? encoder.encode(root) {
            try? data.write(to: mindMapURL(for: noteID), options: .atomic)
            if let idx = index.notes.firstIndex(where: { $0.id == noteID }) {
                index.notes[idx].modifiedAt = Date()
                scheduleIndexSave()
            }
        }
    }

    func loadRecordings(for noteID: UUID) -> [AudioRecordingItem] {
        let url = recordingsURL(for: noteID)
        guard let data = try? Data(contentsOf: url),
              let items = try? decoder.decode([AudioRecordingItem].self, from: data) else {
            return []
        }
        return items
    }

    func saveRecordings(_ items: [AudioRecordingItem], for noteID: UUID) {
        if let data = try? encoder.encode(items) {
            try? data.write(to: recordingsURL(for: noteID), options: .atomic)
        }
    }

    func newRecordingURL(for noteID: UUID) -> URL {
        let dir = audioDirectory(for: noteID)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("rec_\(UUID().uuidString).m4a")
    }

    func recordingURL(filename: String, in noteID: UUID) -> URL {
        audioDirectory(for: noteID).appendingPathComponent(filename)
    }

    func saveImageAsset(_ imageData: Data, for noteID: UUID) -> String? {
        let assets = assetsDirectory(for: noteID)
        try? fileManager.createDirectory(at: assets, withIntermediateDirectories: true)
        let filename = "img_\(UUID().uuidString).png"
        let dest = assets.appendingPathComponent(filename)
        if let image = UIImage(data: imageData), let png = image.pngData() {
            do {
                try png.write(to: dest, options: .atomic)
                return filename
            } catch {
                return nil
            }
        }
        return nil
    }

    func imageURL(filename: String, in noteID: UUID) -> URL {
        assetsDirectory(for: noteID).appendingPathComponent(filename)
    }

    func pdfDocument(for filename: String, in noteID: UUID) -> PDFDocument? {
        let key = "\(noteID.uuidString)/\(filename)"
        if let cached = pdfDocCache[key] {
            return cached
        }
        let url = notebookDirectory(for: noteID).appendingPathComponent(filename)
        guard let doc = PDFDocument(url: url) else { return nil }
        pdfDocCache[key] = doc
        return doc
    }

    func refreshThumbnail(for noteID: UUID, firstPage: NotePage) {
        scheduleThumbnailRefresh(for: noteID, firstPage: firstPage)
    }

    func generateThumbnailNow(for noteID: UUID, firstPage: NotePage) {
        pendingThumbnailTasks[noteID]?.cancel()
        pendingThumbnailTasks.removeValue(forKey: noteID)
        generateThumbnail(for: noteID, firstPage: firstPage)
        let now = Date()
        if let idx = index.notes.firstIndex(where: { $0.id == noteID }) {
            lastPublishedDrawingModified[noteID] = now
            index.notes[idx].modifiedAt = now
            saveIndexNow()
        }
    }

    private func scheduleThumbnailRefresh(for noteID: UUID, firstPage: NotePage) {
        pendingThumbnailTasks[noteID]?.cancel()
        pendingThumbnailTasks[noteID] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled, let self else { return }
            self.generateThumbnail(for: noteID, firstPage: firstPage)
        }
    }

    // MARK: - Flashcard Decks

    @discardableResult
    func createDeck(title: String) -> FlashcardDeck {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let deck = FlashcardDeck(title: trimmed.isEmpty ? "Untitled Deck" : trimmed)
        flashcardDecks.insert(deck, at: 0)
        saveFlashcardDecks()
        return deck
    }

    func updateDeck(_ deck: FlashcardDeck) {
        if let idx = flashcardDecks.firstIndex(where: { $0.id == deck.id }) {
            var updated = deck
            updated.modifiedAt = Date()
            flashcardDecks[idx] = updated
            saveFlashcardDecks()
        }
    }

    func deleteDeck(id: UUID) {
        flashcardDecks.removeAll { $0.id == id }
        saveFlashcardDecks()
    }

    private func generateThumbnail(for noteID: UUID, firstPage: NotePage) {
        let targetWidth: CGFloat = 320
        let totalSize = firstPage.size
        let scale = targetWidth / max(1, totalSize.width)
        let thumbSize = CGSize(width: targetWidth, height: max(180, totalSize.height * scale))

        let renderer = UIGraphicsImageRenderer(size: thumbSize)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            cg.scaleBy(x: scale, y: scale)
            let pageRect = CGRect(origin: .zero, size: totalSize)
            let baseRect = CGRect(origin: .zero, size: firstPage.baseContentSize)

            switch firstPage.kind {
            case .note(let template, let theme):
                PaperTemplateRenderer.draw(template: template, theme: theme, in: pageRect, context: cg)
            case .pdf(let pdfFilename, let pageIndex):
                UIColor.white.setFill()
                cg.fill(pageRect)
                if let doc = pdfDocument(for: pdfFilename, in: noteID),
                   let pdfPage = doc.page(at: pageIndex) {
                    PDFPageRenderer.draw(pdfPage: pdfPage, in: baseRect, context: cg, darkFilter: firstPage.pdfDarkFilter)
                }
                if firstPage.rightNoteMargin > 0 {
                    let marginRect = CGRect(x: firstPage.width, y: 0, width: firstPage.rightNoteMargin, height: firstPage.height)
                    PaperTemplateRenderer.drawRightNoteMargin(in: marginRect, context: cg)
                }
            }

            let isDarkPaper: Bool
            switch firstPage.kind {
            case .note(_, let theme): isDarkPaper = theme.isDark
            case .pdf: isDarkPaper = firstPage.pdfDarkFilter
            }

            for imgAnn in firstPage.images {
                let url = imageURL(filename: imgAnn.filename, in: noteID)
                if let uiImg = UIImage(contentsOfFile: url.path) {
                    uiImg.draw(in: imgAnn.frame)
                }
            }

            for stamp in firstPage.stamps {
                StampRenderer.draw(stamp, in: stamp.frame, context: cg, onDarkPaper: isDarkPaper)
            }

            for textBox in firstPage.textBoxes {
                if let bgHex = textBox.backgroundHex, !bgHex.isEmpty {
                    let bgPath = UIBezierPath(roundedRect: textBox.frame, cornerRadius: 8)
                    UIColor(hex: bgHex).withAlphaComponent(0.92).setFill()
                    bgPath.fill()
                }
                let font: UIFont = textBox.isBold
                    ? .boldSystemFont(ofSize: textBox.fontSize)
                    : .systemFont(ofSize: textBox.fontSize)
                let inkColor: UIColor = (textBox.backgroundHex != nil && !(textBox.backgroundHex?.isEmpty ?? true))
                    ? UIColor(hex: textBox.colorHex)
                    : UIColor.adaptiveInk(hex: textBox.colorHex, onDarkPaper: isDarkPaper)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: inkColor
                ]
                let insetFrame = textBox.frame.insetBy(dx: 6, dy: 6)
                (textBox.text as NSString).draw(
                    with: insetFrame,
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: attrs,
                    context: nil
                )
            }

            for stroke in firstPage.customStrokes {
                CustomStrokeRenderer.draw(stroke, in: cg, onDarkPaper: isDarkPaper)
            }

            let drawing = loadDrawing(for: firstPage, in: noteID)
            if !drawing.bounds.isEmpty {
                let drawingImage = drawing.image(from: pageRect, scale: 1.0)
                drawingImage.draw(in: pageRect)
            }

            for revealer in firstPage.revealers {
                CustomStrokeRenderer.drawRevealer(revealer, in: cg, forExport: false)
            }
        }

        if let data = img.pngData() {
            try? data.write(to: thumbnailURL(for: noteID), options: .atomic)
        }
    }
}
