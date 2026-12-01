import Foundation
import UIKit
import PDFKit
import PencilKit

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var index: LibraryIndex = LibraryIndex()
    @Published var lastErrorMessage: String?

    private let fileManager = FileManager.default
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

    private var notebooksDirectory: URL {
        rootDirectory.appendingPathComponent("Notebooks", isDirectory: true)
    }

    init() {
        ensureDirectories()
        loadIndex()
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

    func thumbnailURL(for noteID: UUID) -> URL {
        notebookDirectory(for: noteID).appendingPathComponent("thumbnail.png")
    }

    private func pagesURL(for noteID: UUID) -> URL {
        notebookDirectory(for: noteID).appendingPathComponent("pages.json")
    }

    private func loadIndex() {
        guard fileManager.fileExists(atPath: indexURL.path) else {
            index = LibraryIndex()
            saveIndex()
            return
        }
        do {
            let data = try Data(contentsOf: indexURL)
            index = try decoder.decode(LibraryIndex.self, from: data)
        } catch {
            lastErrorMessage = "Failed to load library index: \(error.localizedDescription)"
        }
    }

    private func saveIndex() {
        do {
            let data = try encoder.encode(index)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            lastErrorMessage = "Failed to save library index: \(error.localizedDescription)"
        }
    }

    // MARK: - Queries

    func filteredNotes(filter: LibraryFilter, searchText: String, sort: SortOption) -> [NoteMetadata] {
        var result = index.notes.filter { note in
            switch filter {
            case .all:
                return true
            case .favorites:
                return note.isFavorite
            case .pdfs:
                return note.hasPDF
            case .folder(let folderID):
                return note.folderID == folderID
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
        index.notes.filter { $0.folderID == folderID }.count
    }

    // MARK: - Folder Operations

    @discardableResult
    func createFolder(name: String, colorHex: String = "#007AFF") -> Folder {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = Folder(name: trimmed.isEmpty ? "Untitled Folder" : trimmed, colorHex: colorHex)
        index.folders.append(folder)
        saveIndex()
        return folder
    }

    func renameFolder(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = index.folders.firstIndex(where: { $0.id == id }) else { return }
        index.folders[idx].name = trimmed
        saveIndex()
    }

    func deleteFolder(id: UUID) {
        index.folders.removeAll { $0.id == id }
        for i in index.notes.indices where index.notes[i].folderID == id {
            index.notes[i].folderID = nil
        }
        saveIndex()
    }

    // MARK: - Note Creation & PDF Import

    @discardableResult
    func createNote(
        title: String,
        folderID: UUID? = nil,
        template: PaperTemplate = .lined,
        theme: PaperTheme = .white,
        orientation: PageOrientation = .portrait
    ) -> NoteMetadata {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = NoteMetadata(
            title: trimmed.isEmpty ? "Untitled Note" : trimmed,
            folderID: folderID,
            hasPDF: false,
            pageCount: 1,
            defaultTemplate: template,
            defaultTheme: theme
        )
        let dir = notebookDirectory(for: note.id)
        let assets = assetsDirectory(for: note.id)
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: assets, withIntermediateDirectories: true)

        let size = orientation.pageSize
        let firstPage = NotePage(
            kind: .note(template: template, theme: theme),
            width: size.width,
            height: size.height
        )
        savePages([firstPage], for: note.id)
        generateThumbnail(for: note.id, firstPage: firstPage)

        index.notes.insert(note, at: 0)
        saveIndex()
        return note
    }

    @discardableResult
    func importPDF(from externalURL: URL, folderID: UUID? = nil) -> NoteMetadata? {
        let didAccess = externalURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                externalURL.stopAccessingSecurityScopedResource()
            }
        }

        guard let pdfDoc = PDFDocument(url: externalURL), pdfDoc.pageCount > 0 else {
            lastErrorMessage = "Could not open PDF file."
            return nil
        }

        let noteID = UUID()
        let dir = notebookDirectory(for: noteID)
        let assets = assetsDirectory(for: noteID)
        do {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: assets, withIntermediateDirectories: true)
            let pdfFilename = "source.pdf"
            let destPDF = dir.appendingPathComponent(pdfFilename)
            try fileManager.copyItem(at: externalURL, to: destPDF)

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
                defaultTemplate: .lined,
                defaultTheme: .white
            )

            savePages(pages, for: noteID)
            generateThumbnail(for: noteID, firstPage: pages[0])

            index.notes.insert(note, at: 0)
            saveIndex()
            return note
        } catch {
            try? fileManager.removeItem(at: dir)
            lastErrorMessage = "Failed to import PDF: \(error.localizedDescription)"
            return nil
        }
    }

    private func normalizedPageSize(for pdfPage: PDFPage) -> CGSize {
        let rawBounds = pdfPage.bounds(for: .cropBox)
        let isRotated = (pdfPage.rotation % 180) != 0
        let visualW = max(1, isRotated ? rawBounds.height : rawBounds.width)
        let visualH = max(1, isRotated ? rawBounds.width : rawBounds.height)
        // Normalize width to 768pt so PencilKit strokes have uniform thickness across all PDFs
        let targetWidth: CGFloat = 768
        let targetHeight = (visualH / visualW) * targetWidth
        return CGSize(width: targetWidth, height: max(200, targetHeight))
    }

    // MARK: - Note Metadata Mutations

    func metadata(for noteID: UUID) -> NoteMetadata? {
        index.notes.first { $0.id == noteID }
    }

    func renameNote(id: UUID, newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = index.notes.firstIndex(where: { $0.id == id }) else { return }
        index.notes[idx].title = trimmed
        index.notes[idx].modifiedAt = Date()
        saveIndex()
    }

    func toggleFavorite(id: UUID) {
        guard let idx = index.notes.firstIndex(where: { $0.id == id }) else { return }
        index.notes[idx].isFavorite.toggle()
        saveIndex()
    }

    func moveNote(id: UUID, toFolder folderID: UUID?) {
        guard let idx = index.notes.firstIndex(where: { $0.id == id }) else { return }
        index.notes[idx].folderID = folderID
        index.notes[idx].modifiedAt = Date()
        saveIndex()
    }

    func deleteNote(id: UUID) {
        index.notes.removeAll { $0.id == id }
        try? fileManager.removeItem(at: notebookDirectory(for: id))
        saveIndex()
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
                createdAt: now,
                modifiedAt: now
            )
            index.notes.insert(copy, at: 0)
            saveIndex()
            return copy
        } catch {
            lastErrorMessage = "Failed to duplicate note: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: - Pages, Drawings & Assets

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

    func savePages(_ pages: [NotePage], for noteID: UUID) {
        do {
            let data = try encoder.encode(pages)
            try data.write(to: pagesURL(for: noteID), options: .atomic)
            if let idx = index.notes.firstIndex(where: { $0.id == noteID }) {
                index.notes[idx].pageCount = pages.count
                index.notes[idx].modifiedAt = Date()
                saveIndex()
            }
            if let first = pages.first {
                generateThumbnail(for: noteID, firstPage: first)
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

    func saveDrawing(_ drawing: PKDrawing, for page: NotePage, in noteID: UUID) {
        let url = notebookDirectory(for: noteID).appendingPathComponent(page.drawingFilename)
        do {
            try drawing.dataRepresentation().write(to: url, options: .atomic)
            if let idx = index.notes.firstIndex(where: { $0.id == noteID }) {
                index.notes[idx].modifiedAt = Date()
                saveIndex()
            }
        } catch {
            lastErrorMessage = "Failed to save drawing: \(error.localizedDescription)"
        }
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
        let url = notebookDirectory(for: noteID).appendingPathComponent(filename)
        return PDFDocument(url: url)
    }

    func refreshThumbnail(for noteID: UUID, firstPage: NotePage) {
        generateThumbnail(for: noteID, firstPage: firstPage)
    }

    private func generateThumbnail(for noteID: UUID, firstPage: NotePage) {
        let targetWidth: CGFloat = 320
        let scale = targetWidth / max(1, firstPage.width)
        let thumbSize = CGSize(width: targetWidth, height: max(180, firstPage.height * scale))

        let renderer = UIGraphicsImageRenderer(size: thumbSize)
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            cg.scaleBy(x: scale, y: scale)
            let pageRect = CGRect(origin: .zero, size: firstPage.size)

            switch firstPage.kind {
            case .note(let template, let theme):
                PaperTemplateRenderer.draw(template: template, theme: theme, in: pageRect, context: cg)
            case .pdf(let pdfFilename, let pageIndex):
                UIColor.white.setFill()
                cg.fill(pageRect)
                if let doc = pdfDocument(for: pdfFilename, in: noteID),
                   let pdfPage = doc.page(at: pageIndex) {
                    PDFPageRenderer.draw(pdfPage: pdfPage, in: pageRect, context: cg)
                }
            }

            for stroke in firstPage.customStrokes {
                CustomStrokeRenderer.draw(stroke, in: cg)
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
