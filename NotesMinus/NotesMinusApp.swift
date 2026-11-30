import SwiftUI

@main
struct NotesMinusApp: App {
    @StateObject private var store = LibraryStore()
    @State private var pendingOpenNoteID: UUID?

    var body: some Scene {
        WindowGroup {
            LibraryView(pendingOpenNoteID: $pendingOpenNoteID)
                .environmentObject(store)
                .onOpenURL { url in
                    if url.pathExtension.lowercased() == "pdf",
                       let imported = store.importPDF(from: url) {
                        pendingOpenNoteID = imported.id
                    }
                }
        }
    }
}
