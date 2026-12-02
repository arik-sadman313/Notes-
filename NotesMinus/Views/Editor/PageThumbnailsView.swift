import SwiftUI
import PDFKit
import PencilKit

struct PageThumbnailsView: View {
    let note: NoteMetadata
    @Binding var pages: [NotePage]
    @Binding var activePageIndex: Int
    let store: LibraryStore
    let onSelectPage: (Int) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                    HStack(spacing: 14) {
                        PageThumbnailPreview(noteID: note.id, page: page, store: store)
                            .frame(width: 64, height: 84)
                            .cornerRadius(6)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(index == activePageIndex ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: index == activePageIndex ? 2 : 1)
                            )

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Page \(index + 1)")
                                .font(.headline)
                            Text(pageSubtitle(page))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Menu {
                            Button {
                                insertBlankPage(after: index)
                            } label: {
                                Label("Insert Blank Page After", systemImage: "doc.badge.plus")
                            }

                            Button {
                                duplicatePage(at: index)
                            } label: {
                                Label("Duplicate Page", systemImage: "plus.square.on.square")
                            }

                            Button {
                                togglePageOrientation(at: index)
                            } label: {
                                Label("Swap Portrait / Landscape", systemImage: "rotate.right")
                            }

                            if pages.count > 1 {
                                Button(role: .destructive) {
                                    deletePage(at: index)
                                } label: {
                                    Label("Delete Page", systemImage: "trash")
                                }
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onSelectPage(index)
                        dismiss()
                    }
                }
                .onMove { source, destination in
                    let activeID = pages.indices.contains(activePageIndex) ? pages[activePageIndex].id : nil
                    pages.move(fromOffsets: source, toOffset: destination)
                    if let activeID, let movedIdx = pages.firstIndex(where: { $0.id == activeID }) {
                        activePageIndex = movedIdx
                    }
                    store.savePages(pages, for: note.id)
                }
                .onDelete { offsets in
                    guard pages.count - offsets.count >= 1 else { return }
                    pages.remove(atOffsets: offsets)
                    activePageIndex = min(activePageIndex, max(0, pages.count - 1))
                    store.savePages(pages, for: note.id)
                }
            }
            .navigationTitle("Pages (\(pages.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        insertBlankPage(after: pages.count - 1)
                    } label: {
                        Label("Add Page", systemImage: "plus")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func pageSubtitle(_ page: NotePage) -> String {
        switch page.kind {
        case .note(let template, let theme):
            return "\(template.displayName) · \(theme.displayName)"
        case .pdf(_, let pageIndex):
            return "PDF Page \(pageIndex + 1)"
        }
    }

    private func insertBlankPage(after index: Int) {
        let reference = pages[max(0, min(index, pages.count - 1))]
        let newPage = NotePage(
            kind: .note(template: note.defaultTemplate, theme: note.defaultTheme),
            width: reference.width,
            height: reference.height
        )
        let insertionIndex = min(pages.count, index + 1)
        pages.insert(newPage, at: insertionIndex)
        store.savePages(pages, for: note.id)
    }

    private func togglePageOrientation(at index: Int) {
        guard pages.indices.contains(index) else { return }
        let w = pages[index].width
        let h = pages[index].height
        pages[index].width = h
        pages[index].height = w
        store.savePages(pages, for: note.id)
    }

    private func duplicatePage(at index: Int) {
        let source = pages[index]
        let copy = NotePage(
            kind: source.kind,
            width: source.width,
            height: source.height,
            textBoxes: source.textBoxes.map {
                TextBoxAnnotation(
                    text: $0.text,
                    x: $0.x,
                    y: $0.y,
                    width: $0.width,
                    height: $0.height,
                    fontSize: $0.fontSize,
                    colorHex: $0.colorHex,
                    isBold: $0.isBold,
                    backgroundHex: $0.backgroundHex
                )
            },
            images: source.images.map {
                ImageAnnotation(
                    filename: $0.filename,
                    x: $0.x,
                    y: $0.y,
                    width: $0.width,
                    height: $0.height
                )
            },
            customStrokes: source.customStrokes.map {
                CustomStrokeAnnotation(
                    style: $0.style,
                    shapeKind: $0.shapeKind,
                    points: $0.points,
                    colorHex: $0.colorHex,
                    lineWidth: $0.lineWidth,
                    opacity: $0.opacity
                )
            },
            revealers: source.revealers.map {
                RevealerAnnotation(
                    x: $0.x,
                    y: $0.y,
                    width: $0.width,
                    height: $0.height,
                    colorHex: $0.colorHex,
                    isRevealed: $0.isRevealed
                )
            },
            stamps: source.stamps.map {
                StampAnnotation(
                    kind: $0.kind,
                    x: $0.x,
                    y: $0.y,
                    width: $0.width,
                    height: $0.height,
                    colorHex: $0.colorHex,
                    lineWidth: $0.lineWidth
                )
            },
            pdfDarkFilter: source.pdfDarkFilter,
            rightNoteMargin: source.rightNoteMargin
        )
        let drawing = store.loadDrawing(for: source, in: note.id)
        store.saveDrawing(drawing, for: copy, in: note.id, broadcast: false)
        pages.insert(copy, at: index + 1)
        store.savePages(pages, for: note.id)
    }

    private func deletePage(at index: Int) {
        guard pages.count > 1 else { return }
        pages.remove(at: index)
        activePageIndex = min(activePageIndex, pages.count - 1)
        store.savePages(pages, for: note.id)
    }
}

private struct PageThumbnailPreview: View {
    let noteID: UUID
    let page: NotePage
    let store: LibraryStore

    @State private var image: UIImage?

    private var previewSignature: String {
        "\(page.id)-\(page.pdfDarkFilter)-\(page.rightNoteMargin)-\(page.width)-\(page.height)-\(page.customStrokes.count)-\(page.images.count)-\(page.stamps.count)-\(page.textBoxes.count)"
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color(.systemBackground)
            }
        }
        .task(id: previewSignature) {
            image = renderPreview()
        }
    }

    @MainActor
    private func renderPreview() -> UIImage {
        let thumbW: CGFloat = 128
        let totalSize = page.size
        let scale = thumbW / max(1, totalSize.width)
        let thumbSize = CGSize(width: thumbW, height: max(64, totalSize.height * scale))
        let renderer = UIGraphicsImageRenderer(size: thumbSize)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            cg.scaleBy(x: scale, y: scale)
            let rect = CGRect(origin: .zero, size: totalSize)
            let baseRect = CGRect(origin: .zero, size: page.baseContentSize)
            switch page.kind {
            case .note(let template, let theme):
                PaperTemplateRenderer.draw(template: template, theme: theme, in: rect, context: cg)
            case .pdf(let pdfFilename, let pageIndex):
                UIColor.white.setFill()
                cg.fill(rect)
                if let doc = store.pdfDocument(for: pdfFilename, in: noteID),
                   let pdfPage = doc.page(at: pageIndex) {
                    PDFPageRenderer.draw(pdfPage: pdfPage, in: baseRect, context: cg, darkFilter: page.pdfDarkFilter)
                }
                if page.rightNoteMargin > 0 {
                    let marginRect = CGRect(x: page.width, y: 0, width: page.rightNoteMargin, height: page.height)
                    PaperTemplateRenderer.drawRightNoteMargin(in: marginRect, context: cg)
                }
            }

            let isDarkPaper: Bool
            switch page.kind {
            case .note(_, let theme): isDarkPaper = theme.isDark
            case .pdf: isDarkPaper = page.pdfDarkFilter
            }

            for imgAnn in page.images {
                let url = store.imageURL(filename: imgAnn.filename, in: noteID)
                if let uiImg = UIImage(contentsOfFile: url.path) {
                    uiImg.draw(in: imgAnn.frame)
                }
            }
            for stamp in page.stamps {
                StampRenderer.draw(stamp, in: stamp.frame, context: cg, onDarkPaper: isDarkPaper)
            }
            for textBox in page.textBoxes {
                if let bgHex = textBox.backgroundHex, !bgHex.isEmpty {
                    let bgPath = UIBezierPath(roundedRect: textBox.frame, cornerRadius: 8)
                    UIColor(hex: bgHex).withAlphaComponent(0.92).setFill()
                    bgPath.fill()
                }
                let font: UIFont = textBox.isBold ? .boldSystemFont(ofSize: textBox.fontSize) : .systemFont(ofSize: textBox.fontSize)
                let inkColor = (textBox.backgroundHex != nil && !(textBox.backgroundHex?.isEmpty ?? true))
                    ? UIColor(hex: textBox.colorHex)
                    : UIColor.adaptiveInk(hex: textBox.colorHex, onDarkPaper: isDarkPaper)
                (textBox.text as NSString).draw(
                    with: textBox.frame.insetBy(dx: 6, dy: 6),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: [.font: font, .foregroundColor: inkColor],
                    context: nil
                )
            }
            for stroke in page.customStrokes {
                CustomStrokeRenderer.draw(stroke, in: cg, onDarkPaper: isDarkPaper)
            }
            let drawing = store.loadDrawing(for: page, in: noteID)
            if !drawing.bounds.isEmpty {
                drawing.image(from: rect, scale: 1.0).draw(in: rect)
            }
            for revealer in page.revealers {
                CustomStrokeRenderer.drawRevealer(revealer, in: cg, forExport: false)
            }
        }
    }
}
