import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Binding var pendingOpenNoteID: UUID?

    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var security: SecurityManager

    @State private var selectedFilter: LibraryFilter? = .all
    @State private var columnVisibility: NavigationSplitViewVisibility = .automatic
    @State private var searchText: String = ""
    @State private var sortOption: SortOption = .modifiedDesc
    @State private var navigationPath: [UUID] = []

    private enum LibrarySheet: Identifiable {
        case newNote
        case wifiImport
        case settings
        case coverPicker(NoteMetadata)
        case moveNote(NoteMetadata)
        case share(URL)

        var id: String {
            switch self {
            case .newNote: return "newNote"
            case .wifiImport: return "wifiImport"
            case .settings: return "settings"
            case .coverPicker(let n): return "cover_\(n.id.uuidString)"
            case .moveNote(let n): return "move_\(n.id.uuidString)"
            case .share(let u): return "share_\(u.lastPathComponent)"
            }
        }
    }

    @State private var activeSheet: LibrarySheet?
    @State private var showingNewMindMapAlert = false
    @State private var newMindMapTitle = ""
    @State private var showingNewFolderAlert = false
    @State private var newFolderName = ""

    @State private var renamingNote: NoteMetadata?
    @State private var renameNoteTitle = ""

    @State private var renamingFolder: Folder?
    @State private var renameFolderTitle = ""

    // Security & Passcode Lock
    @State private var isAuthenticatingNote = false
    @State private var pendingUnlockNote: NoteMetadata?
    @State private var pendingRemoveLockNote: NoteMetadata?
    @State private var passcodeInput = ""
    @State private var pendingSetPasscodeForNote: NoteMetadata?
    @State private var newPasscodeText = ""
    @State private var passcodeErrorMessage: String?
    @State private var pendingTrashActionNote: NoteMetadata?
    @State private var showingEmptyTrashConfirm = false

    private let folderColors: [(name: String, hex: String)] = [
        ("Blue", "#007AFF"),
        ("Green", "#34C759"),
        ("Orange", "#FF9500"),
        ("Purple", "#AF52DE"),
        ("Red", "#FF3B30"),
        ("Teal", "#5AC8FA")
    ]

    private let gridColumns = [
        GridItem(.adaptive(minimum: 155, maximum: 205), spacing: 18)
    ]

    private var activeFilter: LibraryFilter {
        selectedFilter ?? .all
    }

    private var currentFolderID: UUID? {
        if case .folder(let fid) = activeFilter {
            return fid
        }
        return nil
    }

    private var displayedNotes: [NoteMetadata] {
        store.filteredNotes(filter: activeFilter, searchText: searchText, sort: sortOption)
    }

    private var navigationTitle: String {
        switch activeFilter {
        case .all: return "All Notes"
        case .favorites: return "Favorites"
        case .pdfs: return "PDFs"
        case .mindMaps: return "Mind Maps"
        case .flashcards: return "Flashcards"
        case .trash: return "Trash"
        case .folder(let id):
            return store.index.folders.first(where: { $0.id == id })?.name ?? "Folder"
        }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: $selectedFilter) {
                Section("Library") {
                    Label("All Notes", systemImage: "doc.on.doc")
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
                        Label("Trash", systemImage: "trash")
                        Spacer()
                        if store.trashCount > 0 {
                            Text("\(store.trashCount)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tag(LibraryFilter.trash)
                }

                Section("Folders") {
                    ForEach(store.index.folders) { folder in
                        HStack {
                            Label {
                                Text(folder.name)
                            } icon: {
                                Image(systemName: "folder.fill")
                                    .foregroundStyle(Color(UIColor(hex: folder.colorHex)))
                            }
                            Spacer()
                            Text("\(store.noteCount(for: folder.id))")
                                .font(.caption2.monospacedDigit())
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

                            Menu {
                                ForEach(folderColors, id: \.hex) { choice in
                                    Button {
                                        store.updateFolderColor(id: folder.id, colorHex: choice.hex)
                                    } label: {
                                        Label {
                                            Text(choice.name)
                                        } icon: {
                                            Image(systemName: "circle.fill")
                                                .foregroundStyle(Color(UIColor(hex: choice.hex)))
                                        }
                                    }
                                }
                            } label: {
                                Label("Folder Color", systemImage: "paintpalette")
                            }

                            Button(role: .destructive) {
                                if selectedFilter == .folder(folder.id) {
                                    selectedFilter = .all
                                }
                                store.deleteFolder(id: folder.id)
                            } label: {
                                Label("Delete Folder", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("Notes-")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        newFolderName = ""
                        showingNewFolderAlert = true
                    } label: {
                        Label("New Folder", systemImage: "folder.badge.plus")
                    }

                    Button {
                        activeSheet = .settings
                    } label: {
                        Label("Preferences", systemImage: "gearshape")
                    }
                }
            }
        } detail: {
            NavigationStack(path: $navigationPath) {
                Group {
                    if activeFilter == .flashcards {
                        FlashcardsLibraryView()
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                if activeFilter != .trash {
                                    quickActionStrip
                                }

                                if displayedNotes.isEmpty {
                                    ContentUnavailableView {
                                        Label(emptyStateTitle, systemImage: emptyStateIcon)
                                    } description: {
                                        Text(emptyStateSubtitle)
                                    } actions: {
                                        if activeFilter != .trash {
                                            Button("Create Notebook") {
                                                activeSheet = .newNote
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .accessibilityIdentifier("library.createNotebook")
                                        }
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 280)
                                } else {
                                    LazyVGrid(columns: gridColumns, spacing: 22) {
                                        ForEach(displayedNotes) { note in
                                            NoteCardView(
                                                note: note,
                                                thumbnailURL: store.thumbnailURL(for: note.id)
                                            )
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                if note.isTrashed {
                                                    pendingTrashActionNote = note
                                                } else {
                                                    handleOpenNote(note)
                                                }
                                            }
                                            .contextMenu {
                                                if note.isTrashed {
                                                    trashContextMenu(for: note)
                                                } else {
                                                    noteContextMenu(for: note)
                                                }
                                            }
                                        }
                                    }
                                    .padding(.horizontal)
                                }
                            }
                            .padding(.vertical, 12)
                        }
                        .background(Color(.systemGroupedBackground))
                    }
                }
                .navigationTitle(navigationTitle)
                .searchable(text: $searchText, prompt: "Search notebooks & PDFs")
                .toolbar {
                    if activeFilter == .trash {
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            if store.trashCount > 0 {
                                Button("Restore All") {
                                    store.restoreAllTrash()
                                }
                                Button("Empty Trash", role: .destructive) {
                                    showingEmptyTrashConfirm = true
                                }
                            }
                        }
                    } else if activeFilter != .flashcards {
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            Menu {
                                Picker("Sort by", selection: $sortOption) {
                                    ForEach(SortOption.allCases) { opt in
                                        Text(opt.displayName).tag(opt)
                                    }
                                }
                            } label: {
                                Label("Sort", systemImage: "arrow.up.arrow.down")
                            }

                            Menu {
                                Button {
                                    activeSheet = .newNote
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
                                    presentPDFImporter()
                                } label: {
                                    Label("Import PDF", systemImage: "doc.badge.plus")
                                }

                                Button {
                                    activeSheet = .wifiImport
                                } label: {
                                    Label("Import via Wi-Fi (PC)", systemImage: "wifi")
                                }
                            } label: {
                                Label("New", systemImage: "plus")
                            }

                            Button {
                                activeSheet = .settings
                            } label: {
                                Image(systemName: "gearshape")
                            }
                            .help("Preferences")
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
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .newNote:
                NewNoteSheet(
                    folders: store.index.folders,
                    initialFolderID: currentFolderID,
                    defaultTemplate: store.preferences.defaultTemplate,
                    defaultTheme: store.preferences.defaultTheme,
                    defaultOrientation: store.preferences.defaultOrientation
                ) { title, folderID, template, theme, orientation in
                    let created = store.createNote(
                        title: title,
                        folderID: folderID,
                        template: template,
                        theme: theme,
                        orientation: orientation
                    )
                    openNoteOnNavigationPath(created.id)
                }

            case .wifiImport:
                WiFiImportSheet(targetFolderID: currentFolderID)

            case .settings:
                SettingsSheet(store: store, security: security)

            case .coverPicker(let note):
                CoverPickerSheet(note: note) { chosenCover in
                    store.setCover(chosenCover, for: note.id)
                }

            case .moveNote(let note):
                MoveToFolderSheet(
                    note: note,
                    folders: store.index.folders
                ) { targetFolder in
                    store.moveNote(id: note.id, toFolder: targetFolder)
                }

            case .share(let url):
                ActivityShareSheet(items: [url])
            }
        }
        .alert("New Mind Map", isPresented: $showingNewMindMapAlert) {
            TextField("Mind Map Title", text: $newMindMapTitle)
            Button("Create") {
                let created = store.createMindMap(title: newMindMapTitle, folderID: currentFolderID)
                openNoteOnNavigationPath(created.id)
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("New Folder", isPresented: $showingNewFolderAlert) {
            TextField("Folder Name", text: $newFolderName)
            Button("Create") {
                store.createFolder(name: newFolderName)
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename Note", isPresented: Binding(
            get: { renamingNote != nil },
            set: { if !$0 { renamingNote = nil } }
        )) {
            TextField("Title", text: $renameNoteTitle)
            Button("Save") {
                if let note = renamingNote {
                    store.renameNote(id: note.id, newTitle: renameNoteTitle)
                }
                renamingNote = nil
            }
            Button("Cancel", role: .cancel) { renamingNote = nil }
        }
        .alert("Rename Folder", isPresented: Binding(
            get: { renamingFolder != nil },
            set: { if !$0 { renamingFolder = nil } }
        )) {
            TextField("Folder Name", text: $renameFolderTitle)
            Button("Save") {
                if let folder = renamingFolder {
                    store.renameFolder(id: folder.id, newName: renameFolderTitle)
                }
                renamingFolder = nil
            }
            Button("Cancel", role: .cancel) { renamingFolder = nil }
        }
        .alert("Set Document Passcode", isPresented: Binding(
            get: { pendingSetPasscodeForNote != nil },
            set: { if !$0 { pendingSetPasscodeForNote = nil } }
        )) {
            SecureField("Passcode", text: $newPasscodeText)
            Button("Lock") {
                let trimmed = newPasscodeText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty, let note = pendingSetPasscodeForNote {
                    security.setPasscode(trimmed)
                    store.setLocked(true, for: note.id)
                }
                newPasscodeText = ""
                pendingSetPasscodeForNote = nil
            }
            Button("Cancel", role: .cancel) {
                newPasscodeText = ""
                pendingSetPasscodeForNote = nil
            }
        } message: {
            Text("Set a passcode used when Face ID / Touch ID isn't available.")
        }
        .alert("Unlock Notebook", isPresented: Binding(
            get: { pendingUnlockNote != nil },
            set: { if !$0 { pendingUnlockNote = nil; passcodeInput = "" } }
        )) {
            SecureField("Enter Passcode", text: $passcodeInput)
            Button("Unlock") {
                guard let note = pendingUnlockNote else { return }
                if security.verifyPasscode(passcodeInput) {
                    openNoteOnNavigationPath(note.id)
                } else {
                    passcodeErrorMessage = "Incorrect passcode."
                }
                passcodeInput = ""
                pendingUnlockNote = nil
            }
            Button("Cancel", role: .cancel) {
                passcodeInput = ""
                pendingUnlockNote = nil
            }
        } message: {
            Text("Enter your passcode to open this locked document.")
        }
        .alert("Remove Document Lock", isPresented: Binding(
            get: { pendingRemoveLockNote != nil },
            set: { if !$0 { pendingRemoveLockNote = nil; passcodeInput = "" } }
        )) {
            SecureField("Enter Passcode", text: $passcodeInput)
            Button("Remove Lock", role: .destructive) {
                guard let note = pendingRemoveLockNote else { return }
                if security.verifyPasscode(passcodeInput) {
                    store.setLocked(false, for: note.id)
                } else {
                    passcodeErrorMessage = "Incorrect passcode."
                }
                passcodeInput = ""
                pendingRemoveLockNote = nil
            }
            Button("Cancel", role: .cancel) {
                passcodeInput = ""
                pendingRemoveLockNote = nil
            }
        } message: {
            Text("Verify your passcode to remove the lock on this document.")
        }
        .alert("Notice", isPresented: Binding(
            get: { passcodeErrorMessage != nil },
            set: { if !$0 { passcodeErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(passcodeErrorMessage ?? "")
        }
        .alert("Library Notice", isPresented: Binding(
            get: { store.lastErrorMessage != nil },
            set: { if !$0 { store.lastErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.lastErrorMessage ?? "")
        }
        .confirmationDialog(
            pendingTrashActionNote?.title ?? "Trashed Document",
            isPresented: Binding(
                get: { pendingTrashActionNote != nil },
                set: { if !$0 { pendingTrashActionNote = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let trashed = pendingTrashActionNote {
                Button("Restore Note") {
                    store.restoreFromTrash(id: trashed.id)
                    pendingTrashActionNote = nil
                }
                Button("Delete Forever", role: .destructive) {
                    store.permanentlyDeleteNote(id: trashed.id)
                    pendingTrashActionNote = nil
                }
            }
            Button("Cancel", role: .cancel) {
                pendingTrashActionNote = nil
            }
        }
        .alert("Empty Trash?", isPresented: $showingEmptyTrashConfirm) {
            Button("Delete All Forever", role: .destructive) {
                store.emptyTrash()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes all \(store.trashCount) trashed item\(store.trashCount == 1 ? "" : "s"). This cannot be undone.")
        }
        .onChange(of: navigationPath) { _, newPath in
            withAnimation(.easeInOut(duration: 0.2)) {
                columnVisibility = newPath.isEmpty ? .automatic : .detailOnly
            }
        }
        .onAppear {
            consumePendingOpenNote()
        }
        .onChange(of: pendingOpenNoteID) { _, _ in
            consumePendingOpenNote()
        }
    }

    private func consumePendingOpenNote() {
        guard let targetID = pendingOpenNoteID else { return }
        selectedFilter = .all
        openNoteOnNavigationPath(targetID)
        pendingOpenNoteID = nil
    }

    private func presentPDFImporter() {
        let folderID = currentFolderID
        NativeDocumentPicker.presentPDFPicker(allowsMultipleSelection: true) { urls in
            for url in urls {
                if let imported = store.importPDF(from: url, folderID: folderID), urls.count == 1 {
                    openNoteOnNavigationPath(imported.id)
                }
            }
        }
    }

    private var quickActionStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                QuickActionTile(
                    title: "New Notebook",
                    subtitle: "12 Templates",
                    systemImage: "note.text.badge.plus",
                    tint: .blue
                ) {
                    activeSheet = .newNote
                }

                QuickActionTile(
                    title: "Import PDF",
                    subtitle: "Markup & Search",
                    systemImage: "doc.badge.plus",
                    tint: .orange
                ) {
                    presentPDFImporter()
                }

                QuickActionTile(
                    title: "Mind Map",
                    subtitle: "Branch & Export",
                    systemImage: "point.3.connected.trianglepath.dotted",
                    tint: .purple
                ) {
                    newMindMapTitle = ""
                    showingNewMindMapAlert = true
                }

                QuickActionTile(
                    title: "Wi-Fi Transfer",
                    subtitle: "Send from PC",
                    systemImage: "wifi",
                    tint: .green
                ) {
                    activeSheet = .wifiImport
                }

                QuickActionTile(
                    title: "Flashcards",
                    subtitle: "\(store.flashcardDecks.count) Decks",
                    systemImage: "rectangle.on.rectangle.angled",
                    tint: .pink
                ) {
                    selectedFilter = .flashcards
                }
            }
            .padding(.horizontal)
        }
    }

    private var emptyStateTitle: String {
        switch activeFilter {
        case .trash: return "Trash is Empty"
        case .favorites: return "No Favorites"
        case .pdfs: return "No PDFs Imported"
        case .mindMaps: return "No Mind Maps"
        default: return "No Notes Yet"
        }
    }

    private var emptyStateIcon: String {
        switch activeFilter {
        case .trash: return "trash"
        case .favorites: return "star"
        case .pdfs: return "doc.richtext"
        case .mindMaps: return "point.3.connected.trianglepath.dotted"
        default: return "note.text"
        }
    }

    private var emptyStateSubtitle: String {
        switch activeFilter {
        case .trash: return "Deleted notes appear here so you can restore or permanently delete them."
        default: return "Tap + to create a notebook, mind map, or import a PDF."
        }
    }

    private func openNoteOnNavigationPath(_ id: UUID) {
        if navigationPath.last != id {
            columnVisibility = .detailOnly
            navigationPath = [id]
        }
    }

    private func handleOpenNote(_ note: NoteMetadata) {
        if !note.isLocked {
            openNoteOnNavigationPath(note.id)
            return
        }
        guard !isAuthenticatingNote else { return }
        isAuthenticatingNote = true
        Task {
            let biometricOK = await security.authenticateWithBiometrics()
            await MainActor.run {
                isAuthenticatingNote = false
                if biometricOK {
                    openNoteOnNavigationPath(note.id)
                } else if security.hasPasscode {
                    passcodeInput = ""
                    pendingUnlockNote = note
                } else {
                    passcodeErrorMessage = "Enable Face ID / Touch ID or set a passcode to unlock."
                }
            }
        }
    }

    private func requestRemoveLock(for note: NoteMetadata) {
        guard !isAuthenticatingNote else { return }
        isAuthenticatingNote = true
        Task {
            let biometricOK = await security.authenticateWithBiometrics()
            await MainActor.run {
                isAuthenticatingNote = false
                if biometricOK {
                    store.setLocked(false, for: note.id)
                } else if security.hasPasscode {
                    passcodeInput = ""
                    pendingRemoveLockNote = note
                } else {
                    store.setLocked(false, for: note.id)
                }
            }
        }
    }

    @ViewBuilder
    private func trashContextMenu(for note: NoteMetadata) -> some View {
        Button {
            store.restoreFromTrash(id: note.id)
        } label: {
            Label("Restore", systemImage: "arrow.uturn.backward")
        }

        Button(role: .destructive) {
            store.permanentlyDeleteNote(id: note.id)
        } label: {
            Label("Delete Forever", systemImage: "trash.slash")
        }
    }

    @ViewBuilder
    private func noteContextMenu(for note: NoteMetadata) -> some View {
        Button {
            renameNoteTitle = note.title
            renamingNote = note
        } label: {
            Label("Rename", systemImage: "pencil")
        }

        Button {
            store.toggleFavorite(id: note.id)
        } label: {
            Label(note.isFavorite ? "Unfavorite" : "Favorite", systemImage: note.isFavorite ? "star.slash" : "star")
        }

        Button {
            activeSheet = .coverPicker(note)
        } label: {
            Label("Change Cover", systemImage: "book.closed")
        }

        Button {
            if note.isLocked {
                requestRemoveLock(for: note)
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
            activeSheet = .moveNote(note)
        } label: {
            Label("Move to Folder", systemImage: "folder")
        }

        if !note.isLocked {
            Button {
                _ = store.duplicateNote(id: note.id)
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }

            if note.documentKind == .notebook {
                Button {
                    let pages = store.loadPages(for: note.id)
                    if let url = PDFExporter.exportPDF(note: note, pages: pages, store: store) {
                        activeSheet = .share(url)
                    }
                } label: {
                    Label("Export PDF", systemImage: "square.and.arrow.up")
                }
            } else {
                Button {
                    let root = store.loadMindMap(for: note.id)
                    if let url = PDFExporter.exportMindMapPDF(title: note.title, root: root) {
                        activeSheet = .share(url)
                    }
                } label: {
                    Label("Export Mind Map PDF", systemImage: "square.and.arrow.up")
                }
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

private struct QuickActionTile: View {
    let title: String
    let subtitle: String
    let systemImage: String
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(tint.gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.primary.opacity(0.06), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.04), radius: 4, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("library.quick.\(title)")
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
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }

                ForEach(folders) { folder in
                    Button {
                        onSelect(folder.id)
                        dismiss()
                    } label: {
                        HStack {
                            Label(folder.name, systemImage: "folder.fill")
                            Spacer()
                            if note.folderID == folder.id {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Move Document")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
