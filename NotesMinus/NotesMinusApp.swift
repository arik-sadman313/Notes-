import SwiftUI

@main
struct NotesMinusApp: App {
    @StateObject private var store = LibraryStore()
    @StateObject private var security = SecurityManager()
    @State private var pendingOpenNoteID: UUID?

    var body: some Scene {
        WindowGroup {
            LibraryView(pendingOpenNoteID: $pendingOpenNoteID)
                .environmentObject(store)
                .environmentObject(security)
                .onOpenURL { url in
                    if url.pathExtension.lowercased() == "pdf",
                       let imported = store.importPDF(from: url) {
                        pendingOpenNoteID = imported.id
                    }
                }
        }
    }
}
