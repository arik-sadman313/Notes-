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
                        if let bgHex = textBox.backgroundHex {
                            let bgPath = UIBezierPath(roundedRect: textBox.frame, cornerRadius: 8)
                            UIColor(hex: bgHex).withAlphaComponent(0.9).setFill()
                            bgPath.fill()
                        }
                        let font: UIFont = textBox.isBold
                            ? .boldSystemFont(ofSize: textBox.fontSize)
                            : .systemFont(ofSize: textBox.fontSize)
                        let attrs: [NSAttributedString.Key: Any] = [
                            .font: font,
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
