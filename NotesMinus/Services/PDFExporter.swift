import UIKit
import PDFKit
import PencilKit

enum PDFExporter {
    @MainActor
    static func exportPDF(
        note: NoteMetadata,
        pages: [NotePage],
        store: LibraryStore,
        pageIndices: [Int]? = nil
    ) -> URL? {
        let selectedPages: [NotePage]
        if let indices = pageIndices {
            selectedPages = indices.compactMap { pages.indices.contains($0) ? pages[$0] : nil }
        } else {
            selectedPages = pages
        }
        guard !selectedPages.isEmpty else { return nil }

        let safeName = note.title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(safeName.isEmpty ? "NotesMinusExport" : safeName)-\(UUID().uuidString.prefix(6)).pdf")

        let firstBounds = CGRect(origin: .zero, size: selectedPages[0].size)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            kCGPDFContextTitle as String: note.title,
            kCGPDFContextCreator as String: "Notes-"
        ]

        let renderer = UIGraphicsPDFRenderer(bounds: firstBounds, format: format)
        var pdfCache: [String: PDFDocument] = [:]

        do {
            try renderer.writePDF(to: outputURL) { context in
                for page in selectedPages {
                    let pageBounds = CGRect(origin: .zero, size: page.size)
                    context.beginPage(withBounds: pageBounds, pageInfo: [:])
                    let cg = context.cgContext
                    renderPage(page, noteID: note.id, store: store, pdfCache: &pdfCache, in: pageBounds, context: cg)
                }
            }
            return outputURL
        } catch {
            store.lastErrorMessage = "Failed to export PDF: \(error.localizedDescription)"
            return nil
        }
    }

    @MainActor
    static func exportPageAsImage(note: NoteMetadata, page: NotePage, store: LibraryStore) -> URL? {
        let pageBounds = CGRect(origin: .zero, size: page.size)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 2.0
        let renderer = UIGraphicsImageRenderer(bounds: pageBounds, format: format)
        var pdfCache: [String: PDFDocument] = [:]
        let img = renderer.image { ctx in
            renderPage(page, noteID: note.id, store: store, pdfCache: &pdfCache, in: pageBounds, context: ctx.cgContext)
        }
        guard let pngData = img.pngData() else { return nil }
        let safeName = note.title.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(safeName.isEmpty ? "Page" : safeName)-\(UUID().uuidString.prefix(6)).png")
        do {
            try pngData.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    @MainActor
    private static func renderPage(
        _ page: NotePage,
        noteID: UUID,
        store: LibraryStore,
        pdfCache: inout [String: PDFDocument],
        in pageBounds: CGRect,
        context cg: CGContext
    ) {
        let baseRect = CGRect(origin: .zero, size: page.baseContentSize)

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
                let loaded = store.pdfDocument(for: pdfFilename, in: noteID)
                if let loaded { pdfCache[pdfFilename] = loaded }
                doc = loaded
            }
            if let pdfPage = doc?.page(at: pageIndex) {
                PDFPageRenderer.draw(pdfPage: pdfPage, in: baseRect, context: cg, darkFilter: page.pdfDarkFilter)
            }
            if page.rightNoteMargin > 0 {
                let marginRect = CGRect(x: page.width, y: 0, width: page.rightNoteMargin, height: page.height)
                PaperTemplateRenderer.drawRightNoteMargin(in: marginRect, context: cg)
            }
        }

        for imgAnn in page.images {
            let url = store.imageURL(filename: imgAnn.filename, in: noteID)
            if let uiImg = UIImage(contentsOfFile: url.path) {
                uiImg.draw(in: imgAnn.frame)
            }
        }

        let isDarkPaper: Bool
        switch page.kind {
        case .note(_, let theme): isDarkPaper = theme.isDark
        case .pdf: isDarkPaper = page.pdfDarkFilter
        }

        for stamp in page.stamps {
            StampRenderer.draw(stamp, in: stamp.frame, context: cg, onDarkPaper: isDarkPaper)
        }

        for textBox in page.textBoxes {
            if let bgHex = textBox.backgroundHex {
                let bgPath = UIBezierPath(roundedRect: textBox.frame, cornerRadius: 8)
                UIColor(hex: bgHex).withAlphaComponent(0.92).setFill()
                bgPath.fill()
            }
            let font: UIFont = textBox.isBold
                ? .boldSystemFont(ofSize: textBox.fontSize)
                : .systemFont(ofSize: textBox.fontSize)
            let hasStickyFill = (textBox.backgroundHex != nil && !(textBox.backgroundHex?.isEmpty ?? true))
            let inkColor = UIColor.adaptiveInk(hex: textBox.colorHex, onDarkPaper: isDarkPaper && !hasStickyFill)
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

        for stroke in page.customStrokes {
            CustomStrokeRenderer.draw(stroke, in: cg, onDarkPaper: isDarkPaper)
        }

        let drawing = store.loadDrawing(for: page, in: noteID)
        if !drawing.bounds.isEmpty {
            let strokeImage = drawing.image(from: pageBounds, scale: 2.0)
            strokeImage.draw(in: pageBounds)
        }

        for revealer in page.revealers {
            CustomStrokeRenderer.drawRevealer(revealer, in: cg, forExport: true)
        }
    }

    @MainActor
    static func exportMindMapPDF(title: String, root: MindMapNode) -> URL? {
        let safeName = title
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(safeName.isEmpty ? "MindMap" : safeName)-\(UUID().uuidString.prefix(6)).pdf")

        let levelSpacing: CGFloat = 210
        let leafSpacing: CGFloat = 68

        func leafCount(_ node: MindMapNode) -> Int {
            if node.isCollapsed || node.children.isEmpty { return 1 }
            return node.children.reduce(0) { $0 + leafCount($1) }
        }

        func maxDepth(_ node: MindMapNode, depth: Int = 0) -> Int {
            if node.isCollapsed || node.children.isEmpty { return depth }
            return node.children.map { maxDepth($0, depth: depth + 1) }.max() ?? depth
        }

        let depthCount = maxDepth(root) + 1
        let leaves = leafCount(root)
        let pageW = max(792, CGFloat(depthCount) * levelSpacing + 220)
        let pageH = max(612, CGFloat(leaves) * leafSpacing + 140)
        let pageBounds = CGRect(x: 0, y: 0, width: pageW, height: pageH)

        var nodes: [(node: MindMapNode, pos: CGPoint, isRoot: Bool)] = []
        var edges: [(from: CGPoint, to: CGPoint, colorHex: String)] = []

        func place(_ node: MindMapNode, depth: Int, yStart: CGFloat, parentPos: CGPoint?) {
            let count = leafCount(node)
            let span = CGFloat(count) * leafSpacing
            let yCenter = yStart + span * 0.5 - leafSpacing * 0.5
            let pos = CGPoint(x: 120 + CGFloat(depth) * levelSpacing, y: yCenter)
            nodes.append((node, pos, depth == 0))
            if let parentPos {
                edges.append((parentPos, pos, node.colorHex))
            }
            if !node.isCollapsed {
                var cy = yStart
                for child in node.children {
                    let cs = CGFloat(leafCount(child)) * leafSpacing
                    place(child, depth: depth + 1, yStart: cy, parentPos: pos)
                    cy += cs
                }
            }
        }

        let totalH = CGFloat(leaves) * leafSpacing
        place(root, depth: 0, yStart: (pageH - totalH) * 0.5 + leafSpacing * 0.5, parentPos: nil)

        let renderer = UIGraphicsPDFRenderer(bounds: pageBounds)
        do {
            try renderer.writePDF(to: outputURL) { context in
                context.beginPage()
                let cg = context.cgContext
                UIColor.white.setFill()
                cg.fill(pageBounds)

                for edge in edges {
                    let midX = (edge.from.x + edge.to.x) * 0.5
                    let path = UIBezierPath()
                    path.move(to: edge.from)
                    path.addCurve(to: edge.to, controlPoint1: CGPoint(x: midX, y: edge.from.y), controlPoint2: CGPoint(x: midX, y: edge.to.y))
                    path.lineWidth = 2.5
                    UIColor(hex: edge.colorHex).withAlphaComponent(0.8).setStroke()
                    path.stroke()
                }

                for item in nodes {
                    let font = UIFont.systemFont(ofSize: item.isRoot ? 15 : 13, weight: item.isRoot ? .bold : .medium)
                    let textSize = (item.node.topic as NSString).size(withAttributes: [.font: font])
                    let boxW = min(180, max(72, textSize.width + 24))
                    let boxH = max(32, textSize.height + 14)
                    let boxRect = CGRect(x: item.pos.x - boxW * 0.5, y: item.pos.y - boxH * 0.5, width: boxW, height: boxH)
                    let pill = UIBezierPath(roundedRect: boxRect, cornerRadius: 10)
                    let strokeColor = UIColor(hex: item.node.colorHex)
                    if item.isRoot {
                        strokeColor.setFill()
                        pill.fill()
                    } else {
                        UIColor.white.setFill()
                        pill.fill()
                        strokeColor.setStroke()
                        pill.lineWidth = 1.6
                        pill.stroke()
                    }
                    let attrs: [NSAttributedString.Key: Any] = [
                        .font: font,
                        .foregroundColor: item.isRoot ? UIColor.white : UIColor.label
                    ]
                    (item.node.topic as NSString).draw(
                        in: boxRect.insetBy(dx: 10, dy: 7),
                        withAttributes: attrs
                    )
                }
            }
            return outputURL
        } catch {
            return nil
        }
    }
}
