import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var security: SecurityManager
    @Binding var pendingOpenNoteID: UUID?

    @State private var selectedFilter: LibraryFilter? = .all
    @State private var searchText: String = ""
    @State private var sortOption: SortOption = .modifiedDesc
    @State private var navigationPath = NavigationPath()

    @State private var showingNewNoteSheet = false
    @State private var showingNewMindMapAlert = false
    @State private var newMindMapTitle = ""
    @State private var showingPDFImporter = false
    @State private var showingWiFiImport = false
    @State private var showingNewFolderAlert = false
    @State private var newFolderName = ""

    @State private var renamingNote: NoteMetadata?
    @State private var renameNoteTitle = ""

    @State private var renamingFolder: Folder?
    @State private var renameFolderTitle = ""

    @State private var movingNote: NoteMetadata?
    @State private var coverPickerNote: NoteMetadata?
    @State private var exportedPDFURL: URL?
    @State private var showingShareSheet = false

    // Passcode / Lock state
    @State private var pendingUnlockNote: NoteMetadata?
    @State private var passcodeInput = ""
    @State private var pendingSetPasscodeForNote: NoteMetadata?
    @State private var newPasscodeText = ""
    @State private var passcodeErrorMessage: String?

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
        case .mindMaps: return "Mind Maps"
        case .flashcards: return "Flashcards"
        case .trash: return "Recently Deleted"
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
                    Label("Mind Maps", systemImage: "point.3.connected.trianglepath.dotted")
                        .tag(LibraryFilter.mindMaps)
                    Label("Flashcards", systemImage: "rectangle.on.rectangle.angled")
                        .tag(LibraryFilter.flashcards)
                    HStack {
                        Label("Recently Deleted", systemImage: "trash")
                        Spacer()
                        if store.trashCount > 0 {
                            Text("\(store.trashCount)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tag(LibraryFilter.trash)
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
                    if activeFilter == .flashcards {
                        FlashcardsLibraryView()
                    } else if displayedNotes.isEmpty {
                        ContentUnavailableView {
                            Label(
                                emptyStateTitle,
                                systemImage: emptyStateIcon
                            )
                        } description: {
                            Text(emptyStateDescription)
                        } actions: {
                            if searchText.isEmpty && activeFilter != .trash {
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
                                    Button {
                                        handleOpenNote(note)
                                    } label: {
                                        NoteCardView(
                                            note: note,
                                            thumbnailURL: store.thumbnailURL(for: note.id)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        if activeFilter == .trash {
                                            trashContextMenu(for: note)
                                        } else {
                                            noteContextMenu(for: note)
                                        }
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
                    if activeFilter == .trash && !displayedNotes.isEmpty {
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            Button("Recover All") {
                                store.restoreAllTrash()
                            }
                            Button("Empty Trash", role: .destructive) {
                                store.emptyTrash()
                            }
                        }
                    } else if activeFilter != .flashcards {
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
                                showingWiFiImport = true
                            } label: {
                                Label("Wi-Fi Import", systemImage: "wifi")
                            }

                            Menu {
                                Button {
                                    showingNewNoteSheet = true
                                } label: {
                                    Label("New Notebook", systemImage: "note.text.badge.plus")
                                }
                                Button {
                                    newMindMapTitle = ""
                                    showingNewMindMapAlert = true
                                } label: {
                                    Label("New Mind Map", systemImage: "point.3.connected.trianglepath.dotted")
                                }
                                Button {
                                    showingPDFImporter = true
                                } label: {
                                    Label("Import PDF", systemImage: "doc.badge.plus")
                                }
                            } label: {
                                Image(systemName: "plus.circle.fill")
                            }
                        }
                    }
                }
                .navigationDestination(for: UUID.self) { noteID in
                    if store.metadata(for: noteID)?.documentKind == .mindMap {
                        MindMapEditorView(noteID: noteID)
                    } else {
                        NoteEditorView(noteID: noteID)
                    }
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
        .sheet(isPresented: $showingWiFiImport) {
            WiFiImportSheet(targetFolderID: currentFolderID)
        }
        .sheet(item: $coverPickerNote) { note in
            CoverPickerSheet(note: note) { chosenCover in
                store.setCover(chosenCover, for: note.id)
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
        .alert("New Mind Map", isPresented: $showingNewMindMapAlert) {
            TextField("Title", text: $newMindMapTitle)
            Button("Cancel", role: .cancel) {}
            Button("Create") {
                let created = store.createMindMap(title: newMindMapTitle, folderID: currentFolderID)
                navigationPath.append(created.id)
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
        .alert("Set Document Passcode", isPresented: Binding(
            get: { pendingSetPasscodeForNote != nil },
            set: { if !$0 { pendingSetPasscodeForNote = nil } }
        )) {
            SecureField("Enter Passcode", text: $newPasscodeText)
            Button("Cancel", role: .cancel) { pendingSetPasscodeForNote = nil }
            Button("Lock") {
                if let target = pendingSetPasscodeForNote, !newPasscodeText.trimmingCharacters(in: .whitespaces).isEmpty {
                    security.setPasscode(newPasscodeText)
                    store.setLocked(true, for: target.id)
                }
                newPasscodeText = ""
                pendingSetPasscodeForNote = nil
            }
        } message: {
            Text("This passcode and Face ID / Touch ID will be used to open locked notebooks.")
        }
        .alert("Unlock Notebook", isPresented: Binding(
            get: { pendingUnlockNote != nil },
            set: { if !$0 { pendingUnlockNote = nil } }
        )) {
            SecureField("Passcode", text: $passcodeInput)
            Button("Cancel", role: .cancel) {
                passcodeInput = ""
                pendingUnlockNote = nil
            }
            Button("Unlock") {
                if let target = pendingUnlockNote {
                    if security.verifyPasscode(passcodeInput) {
                        navigationPath.append(target.id)
                        pendingUnlockNote = nil
                    } else {
                        passcodeErrorMessage = "Incorrect passcode."
                    }
                }
                passcodeInput = ""
            }
        } message: {
            Text("Enter your passcode to open this protected document.")
        }
        .alert("Incorrect Passcode", isPresented: Binding(
            get: { passcodeErrorMessage != nil },
            set: { if !$0 { passcodeErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { passcodeErrorMessage = nil }
        } message: {
            Text(passcodeErrorMessage ?? "")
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

    private var emptyStateTitle: String {
        if !searchText.isEmpty { return "No Matching Notes" }
        switch activeFilter {
        case .trash: return "Trash is Empty"
        case .mindMaps: return "No Mind Maps"
        default: return "No Notes Yet"
        }
    }

    private var emptyStateIcon: String {
        if !searchText.isEmpty { return "magnifyingglass" }
        switch activeFilter {
        case .trash: return "trash"
        case .mindMaps: return "point.3.connected.trianglepath.dotted"
        default: return "note.text"
        }
    }

    private var emptyStateDescription: String {
        if !searchText.isEmpty { return "Try a different search query." }
        switch activeFilter {
        case .trash: return "Deleted notes and PDFs will appear here so you can recover them."
        case .mindMaps: return "Create a mind map from the + menu."
        default: return "Create a note or import a PDF to start marking up."
        }
    }

    private func handleOpenNote(_ note: NoteMetadata) {
        if note.isTrashed {
            store.lastErrorMessage = "Can't open \"\(note.title)\" while it is in Recently Deleted. Recover it first."
            return
        }
        if note.isLocked {
            Task {
                let ok = await security.authenticateWithBiometrics()
                if ok {
                    navigationPath.append(note.id)
                } else {
                    passcodeInput = ""
                    pendingUnlockNote = note
                }
            }
            return
        }
        navigationPath.append(note.id)
    }

    @ViewBuilder
    private func trashContextMenu(for note: NoteMetadata) -> some View {
        Button {
            store.restoreFromTrash(id: note.id)
        } label: {
            Label("Recover", systemImage: "arrow.uturn.backward")
        }

        Button(role: .destructive) {
            store.permanentlyDeleteNote(id: note.id)
        } label: {
            Label("Delete Permanently", systemImage: "trash.slash")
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

        if note.documentKind == .notebook {
            Button {
                coverPickerNote = note
            } label: {
                Label("Choose Cover", systemImage: "book.closed")
            }
        }

        Button {
            if note.isLocked {
                store.setLocked(false, for: note.id)
            } else if security.hasPasscode {
                store.setLocked(true, for: note.id)
            } else {
                newPasscodeText = ""
                pendingSetPasscodeForNote = note
            }
        } label: {
            Label(note.isLocked ? "Remove Lock" : "Lock Document", systemImage: note.isLocked ? "lock.open" : "lock")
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

        if note.documentKind == .notebook {
            Button {
                let pages = store.loadPages(for: note.id)
                if let url = PDFExporter.exportPDF(note: note, pages: pages, store: store) {
                    exportedPDFURL = url
                    showingShareSheet = true
                }
            } label: {
                Label("Export PDF", systemImage: "square.and.arrow.up")
            }
        }

        Divider()

        Button(role: .destructive) {
            store.moveToTrash(id: note.id)
        } label: {
            Label("Move to Trash", systemImage: "trash")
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
