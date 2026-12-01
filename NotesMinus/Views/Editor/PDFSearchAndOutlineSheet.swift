import SwiftUI
import PDFKit

struct PDFOutlineEntry: Identifiable {
    let id = UUID()
    let title: String
    let pageIndex: Int
    let depth: Int
}

struct PDFSearchHit: Identifiable {
    let id = UUID()
    let pageIndex: Int
    let snippet: String
}

struct PDFSearchAndOutlineSheet: View {
    let note: NoteMetadata
    @Binding var pages: [NotePage]
    @Binding var activePageIndex: Int
    let store: LibraryStore
    let onSelectPage: (Int) -> Void

    @State private var selectedTab = 0 // 0=Outline, 1=Bookmarks, 2=Search
    @State private var outlineEntries: [PDFOutlineEntry] = []
    @State private var searchQuery = ""
    @State private var searchHits: [PDFSearchHit] = []

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $selectedTab) {
                    Text("Outline").tag(0)
                    Text("Bookmarks").tag(1)
                    Text("Find Text").tag(2)
                }
                .pickerStyle(.segmented)
                .padding()

                if selectedTab == 0 {
                    outlineList
                } else if selectedTab == 1 {
                    bookmarksList
                } else {
                    searchList
                }
            }
            .navigationTitle("Navigator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                loadOutline()
            }
        }
    }

    @ViewBuilder
    private var outlineList: some View {
        if outlineEntries.isEmpty {
            ContentUnavailableView(
                "No PDF Outline",
                systemImage: "list.bullet.indent",
                description: Text("This document does not contain a table of contents.")
            )
        } else {
            List(outlineEntries) { entry in
                Button {
                    onSelectPage(entry.pageIndex)
                    dismiss()
                } label: {
                    HStack {
                        Text(entry.title)
                            .padding(.leading, CGFloat(entry.depth) * 14)
                        Spacer()
                        Text("p.\(entry.pageIndex + 1)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var bookmarksList: some View {
        let bookmarked = pages.enumerated().filter { $0.element.isBookmarked }
        if bookmarked.isEmpty {
            ContentUnavailableView(
                "No Bookmarks",
                systemImage: "bookmark",
                description: Text("Tap the bookmark icon in the editor toolbar to save important pages.")
            )
        } else {
            List {
                ForEach(bookmarked, id: \.element.id) { idx, _ in
                    Button {
                        onSelectPage(idx)
                        dismiss()
                    } label: {
                        HStack {
                            Label("Page \(idx + 1)", systemImage: "bookmark.fill")
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var searchList: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Search text inside PDF...", text: $searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { runPDFSearch() }
                Button("Find") { runPDFSearch() }
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)

            if searchHits.isEmpty {
                ContentUnavailableView(
                    note.hasPDF ? "Search PDF Text" : "PDF Required",
                    systemImage: "doc.text.magnifyingglass",
                    description: Text(note.hasPDF ? "Enter a keyword to locate matching pages." : "Text search is available for imported PDFs.")
                )
            } else {
                List(searchHits) { hit in
                    Button {
                        onSelectPage(hit.pageIndex)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Page \(hit.pageIndex + 1)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                            Text(hit.snippet)
                                .font(.subheadline)
                                .lineLimit(2)
                                .foregroundStyle(.primary)
                        }
                    }
                }
            }
        }
    }

    private func uniquePDFFilenames() -> [String] {
        var seen: Set<String> = []
        var ordered: [String] = []
        for page in pages {
            if case .pdf(let filename, _) = page.kind, seen.insert(filename).inserted {
                ordered.append(filename)
            }
        }
        return ordered
    }

    private func loadOutline() {
        let filenames = uniquePDFFilenames()
        guard !filenames.isEmpty else { return }

        var collected: [PDFOutlineEntry] = []
        for filename in filenames {
            guard let doc = store.pdfDocument(for: filename, in: note.id),
                  let root = doc.outlineRoot else { continue }

            func walk(_ item: PDFOutline, depth: Int) {
                for idx in 0..<item.numberOfChildren {
                    guard let child = item.child(at: idx) else { continue }
                    if let title = child.label,
                       let destPage = child.destination?.page {
                        let pdfIndex = doc.index(for: destPage)
                        if let mappedIndex = pages.firstIndex(where: {
                            if case .pdf(let fn, let pIdx) = $0.kind {
                                return fn == filename && pIdx == pdfIndex
                            }
                            return false
                        }) {
                            collected.append(PDFOutlineEntry(title: title, pageIndex: mappedIndex, depth: depth))
                        }
                    }
                    walk(child, depth: depth + 1)
                }
            }
            walk(root, depth: 0)
        }
        outlineEntries = collected
    }

    private func runPDFSearch() {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let filenames = uniquePDFFilenames()
        guard !q.isEmpty, !filenames.isEmpty else {
            searchHits = []
            return
        }
        var hits: [PDFSearchHit] = []
        for filename in filenames {
            guard let doc = store.pdfDocument(for: filename, in: note.id) else { continue }
            let selections = doc.findString(q, withOptions: .caseInsensitive)
            for sel in selections.prefix(120) {
                guard let pdfPage = sel.pages.first else { continue }
                let pdfIndex = doc.index(for: pdfPage)
                guard let mappedIndex = pages.firstIndex(where: {
                    if case .pdf(let fn, let pIdx) = $0.kind {
                        return fn == filename && pIdx == pdfIndex
                    }
                    return false
                }) else { continue }
                let context = (pdfPage.string ?? sel.string ?? q)
                let snippet = extractSnippet(for: q, in: context)
                hits.append(PDFSearchHit(pageIndex: mappedIndex, snippet: snippet))
            }
        }
        searchHits = hits
    }

    private func extractSnippet(for query: String, in fullText: String) -> String {
        guard let range = fullText.range(of: query, options: .caseInsensitive) else {
            return String(fullText.prefix(100))
        }
        let start = fullText.index(range.lowerBound, offsetBy: -28, limitedBy: fullText.startIndex) ?? fullText.startIndex
        let end = fullText.index(range.upperBound, offsetBy: 48, limitedBy: fullText.endIndex) ?? fullText.endIndex
        return String(fullText[start..<end]).replacingOccurrences(of: "\n", with: " ")
    }
}
