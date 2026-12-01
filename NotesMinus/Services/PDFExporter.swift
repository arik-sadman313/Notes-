import UIKit
import PDFKit
import PencilKit

enum PDFExporter {
    @MainActor
    static func exportPDF(note: NoteMetadata, pages: [NotePage], store: LibraryStore) -> URL? {
        guard !pages.isEmpty else { return nil }

        let safeName = note.title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(safeName.isEmpty ? "NotesMinusExport" : safeName)-\(UUID().uuidString.prefix(6)).pdf")

        let firstBounds = CGRect(origin: .zero, size: pages[0].size)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: note.title,
            kCGPDFContextCreator as String: "Notes-"
        ]

        let renderer = UIGraphicsPDFRenderer(bounds: firstBounds, format: format)
        var pdfCache: [String: PDFDocument] = [:]

        do {
            try renderer.writePDF(to: outputURL) { context in
                for page in pages {
                    let pageBounds = CGRect(origin: .zero, size: page.size)
                    context.beginPage(withBounds: pageBounds, pageInfo: [:])
                    let cg = context.cgContext

                    // 1. Background (paper template or PDF vector page)
                    switch page.kind {
                    case .note(let template, let theme):
                        PaperTemplateRenderer.draw(template: template, theme: theme, in: pageBounds, context: cg)

                    case .pdf(let pdfFilename, let pageIndex):
                        UIColor.white.setFill()
                        cg.fill(pageBounds)
                        let doc: PDFDocument?
                        if let cached = pdfCache[pdfFilename] {
                            doc = cached
                        } else {
                            let loaded = store.pdfDocument(for: pdfFilename, in: note.id)
                            if let loaded { pdfCache[pdfFilename] = loaded }
                            doc = loaded
                        }
                        if let pdfPage = doc?.page(at: pageIndex) {
                            PDFPageRenderer.draw(pdfPage: pdfPage, in: pageBounds, context: cg)
                        }
                    }

                    // 2. Inserted images
                    for imgAnn in page.images {
                        let url = store.imageURL(filename: imgAnn.filename, in: note.id)
                        if let uiImg = UIImage(contentsOfFile: url.path) {
                            uiImg.draw(in: imgAnn.frame)
                        }
                    }

                    // 3. Text boxes
                    for textBox in page.textBoxes {
                        let attrs: [NSAttributedString.Key: Any] = [
                            .font: UIFont.systemFont(ofSize: textBox.fontSize),
                            .foregroundColor: UIColor(hex: textBox.colorHex)
                        ]
                        let insetFrame = textBox.frame.insetBy(dx: 6, dy: 6)
                        (textBox.text as NSString).draw(
                            with: insetFrame,
                            options: [.usesLineFragmentOrigin, .usesFontLeading],
                            attributes: attrs,
                            context: nil
                        )
                    }

                    // 4. Custom line/shape strokes
                    for stroke in page.customStrokes {
                        CustomStrokeRenderer.draw(stroke, in: cg)
                    }

                    // 5. PencilKit strokes
                    let drawing = store.loadDrawing(for: page, in: note.id)
                    if !drawing.bounds.isEmpty {
                        let strokeImage = drawing.image(from: pageBounds, scale: 2.0)
                        strokeImage.draw(in: pageBounds)
                    }

                    // 6. Unrevealed study tape bars
                    for revealer in page.revealers {
                        CustomStrokeRenderer.drawRevealer(revealer, in: cg, forExport: true)
                    }
                }
            }
            return outputURL
        } catch {
            store.lastErrorMessage = "Failed to export PDF: \(error.localizedDescription)"
            return nil
        }
    }
}
