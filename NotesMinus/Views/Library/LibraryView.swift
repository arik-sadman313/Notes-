import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var store: LibraryStore
    @Binding var pendingOpenNoteID: UUID?

    @State private var selectedFilter: LibraryFilter? = .all
    @State private var searchText: String = ""
    @State private var sortOption: SortOption = .modifiedDesc
    @State private var navigationPath = NavigationPath()

    @State private var showingNewNoteSheet = false
    @State private var showingPDFImporter = false
    @State private var showingNewFolderAlert = false
    @State private var newFolderName = ""

    @State private var renamingNote: NoteMetadata?
    @State private var renameNoteTitle = ""

    @State private var renamingFolder: Folder?
    @State private var renameFolderTitle = ""

    @State private var movingNote: NoteMetadata?
    @State private var exportedPDFURL: URL?
    @State private var showingShareSheet = false

    private let gridColumns = [
        GridItem(.adaptive(minimum: 165, maximum: 220), spacing: 18)
    ]

    private var activeFilter: LibraryFilter {
        selectedFilter ?? .all
    }

    private var currentFolderID: UUID? {
        if case .folder(let id) = activeFilter { return id }
        return nil
    }

    private var displayedNotes: [NoteMetadata] {
        store.filteredNotes(filter: activeFilter, searchText: searchText, sort: sortOption)
    }

    private var navigationTitleText: String {
        switch activeFilter {
        case .all: return "All Notes"
        case .favorites: return "Favorites"
        case .pdfs: return "PDFs"
        case .folder(let id):
            return store.index.folders.first(where: { $0.id == id })?.name ?? "Folder"
        }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedFilter) {
                Section("Library") {
                    Label("All Notes", systemImage: "tray.full")
                        .tag(LibraryFilter.all)
                    Label("Favorites", systemImage: "star")
                        .tag(LibraryFilter.favorites)
                    Label("PDFs", systemImage: "doc.richtext")
                        .tag(LibraryFilter.pdfs)
                }

                Section("Folders") {
                    ForEach(store.index.folders) { folder in
                        HStack {
                            Label(folder.name, systemImage: "folder")
                            Spacer()
                            Text("\(store.noteCount(for: folder.id))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .tag(LibraryFilter.folder(folder.id))
                        .contextMenu {
                            Button {
                                renamingFolder = folder
                                renameFolderTitle = folder.name
                            } label: {
                                Label("Rename Folder", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                if case .folder(folder.id) = selectedFilter {
                                    selectedFilter = .all
                                }
                                store.deleteFolder(id: folder.id)
                            } label: {
                                Label("Delete Folder", systemImage: "trash")
                            }
                        }
                    }

                    Button {
                        newFolderName = ""
                        showingNewFolderAlert = true
                    } label: {
                        Label("New Folder", systemImage: "folder.badge.plus")
                    }
                }
            }
            .navigationTitle("Notes-")
        } detail: {
            NavigationStack(path: $navigationPath) {
                Group {
                    if displayedNotes.isEmpty {
                        ContentUnavailableView {
                            Label(
                                searchText.isEmpty ? "No Notes Yet" : "No Matching Notes",
                                systemImage: searchText.isEmpty ? "note.text" : "magnifyingglass"
                            )
                        } description: {
                            Text(searchText.isEmpty ? "Create a note or import a PDF to start marking up." : "Try a different search query.")
                        } actions: {
                            if searchText.isEmpty {
                                HStack(spacing: 12) {
                                    Button("New Note") {
                                        showingNewNoteSheet = true
                                    }
                                    .buttonStyle(.borderedProminent)

                                    Button("Import PDF") {
                                        showingPDFImporter = true
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                    } else {
                        ScrollView {
                            LazyVGrid(columns: gridColumns, spacing: 20) {
                                ForEach(displayedNotes) { note in
                                    NavigationLink(value: note.id) {
                                        NoteCardView(
                                            note: note,
                                            thumbnailURL: store.thumbnailURL(for: note.id)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        noteContextMenu(for: note)
                                    }
                                }
                            }
                            .padding(20)
                        }
                    }
                }
                .navigationTitle(navigationTitleText)
                .searchable(text: $searchText, prompt: "Search notes & PDFs")
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Menu {
                            Picker("Sort By", selection: $sortOption) {
                                ForEach(SortOption.allCases) { option in
                                    Text(option.displayName).tag(option)
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                        }

                        Button {
                            showingPDFImporter = true
                        } label: {
                            Label("Import PDF", systemImage: "doc.badge.plus")
                        }

                        Button {
                            showingNewNoteSheet = true
                        } label: {
                            Label("New Note", systemImage: "square.and.pencil")
                        }
                    }
                }
                .navigationDestination(for: UUID.self) { noteID in
                    NoteEditorView(noteID: noteID)
                }
            }
        }
        .sheet(isPresented: $showingNewNoteSheet) {
            NewNoteSheet(folders: store.index.folders, initialFolderID: currentFolderID) { title, folderID, template, theme, orientation in
                let created = store.createNote(
                    title: title,
                    folderID: folderID,
                    template: template,
                    theme: theme,
                    orientation: orientation
                )
                navigationPath.append(created.id)
            }
        }
        .fileImporter(
            isPresented: $showingPDFImporter,
            allowedContentTypes: [.pdf],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                if let imported = store.importPDF(from: url, folderID: currentFolderID) {
                    navigationPath.append(imported.id)
                }
            }
        }
        .sheet(item: $movingNote) { note in
            MoveToFolderSheet(
                note: note,
                folders: store.index.folders
            ) { folderID in
                store.moveNote(id: note.id, toFolder: folderID)
            }
        }
        .sheet(isPresented: $showingShareSheet) {
            if let exportedPDFURL {
                ActivityShareSheet(items: [exportedPDFURL])
            }
        }
        .alert("New Folder", isPresented: $showingNewFolderAlert) {
            TextField("Folder Name", text: $newFolderName)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let folder = store.createFolder(name: newFolderName)
                selectedFilter = .folder(folder.id)
            }
        }
        .alert("Rename Note", isPresented: Binding(
            get: { renamingNote != nil },
            set: { if !$0 { renamingNote = nil } }
        )) {
            TextField("Title", text: $renameNoteTitle)
            Button("Cancel", role: .cancel) { renamingNote = nil }
            Button("Save") {
                if let note = renamingNote {
                    store.renameNote(id: note.id, newTitle: renameNoteTitle)
                }
                renamingNote = nil
            }
        }
        .alert("Rename Folder", isPresented: Binding(
            get: { renamingFolder != nil },
            set: { if !$0 { renamingFolder = nil } }
        )) {
            TextField("Folder Name", text: $renameFolderTitle)
            Button("Cancel", role: .cancel) { renamingFolder = nil }
            Button("Save") {
                if let folder = renamingFolder {
                    store.renameFolder(id: folder.id, newName: renameFolderTitle)
                }
                renamingFolder = nil
            }
        }
        .alert("Notice", isPresented: Binding(
            get: { store.lastErrorMessage != nil },
            set: { if !$0 { store.lastErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { store.lastErrorMessage = nil }
        } message: {
            Text(store.lastErrorMessage ?? "")
        }
        .onChange(of: pendingOpenNoteID) { _, newID in
            guard let newID else { return }
            navigationPath.append(newID)
            pendingOpenNoteID = nil
        }
    }

    @ViewBuilder
    private func noteContextMenu(for note: NoteMetadata) -> some View {
        Button {
            store.toggleFavorite(id: note.id)
        } label: {
            Label(
                note.isFavorite ? "Unfavorite" : "Favorite",
                systemImage: note.isFavorite ? "star.slash" : "star"
            )
        }

        Button {
            renamingNote = note
            renameNoteTitle = note.title
        } label: {
            Label("Rename", systemImage: "pencil")
        }

        Button {
            movingNote = note
        } label: {
            Label("Move to Folder", systemImage: "folder")
        }

        Button {
            store.duplicateNote(id: note.id)
        } label: {
            Label("Duplicate", systemImage: "plus.square.on.square")
        }

        Button {
            let pages = store.loadPages(for: note.id)
            if let url = PDFExporter.exportPDF(note: note, pages: pages, store: store) {
                exportedPDFURL = url
                showingShareSheet = true
            }
        } label: {
            Label("Export PDF", systemImage: "square.and.arrow.up")
        }

        Divider()

        Button(role: .destructive) {
            store.deleteNote(id: note.id)
        } label: {
            Label("Delete", systemImage: "trash")
        }
    }
}

private struct MoveToFolderSheet: View {
    let note: NoteMetadata
    let folders: [Folder]
    let onSelect: (UUID?) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Button {
                    onSelect(nil)
                    dismiss()
                } label: {
                    HStack {
                        Label("All Notes (No Folder)", systemImage: "tray")
                        Spacer()
                        if note.folderID == nil {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                        }
                    }
                }

                ForEach(folders) { folder in
                    Button {
                        onSelect(folder.id)
                        dismiss()
                    } label: {
                        HStack {
                            Label(folder.name, systemImage: "folder")
                            Spacer()
                            if note.folderID == folder.id {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Move Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
