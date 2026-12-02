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
                .tint(Color(UIColor(hex: store.preferences.accentTheme.colorHex)))
                .onOpenURL { url in
                    guard url.pathExtension.lowercased() == "pdf" else { return }
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer {
                        if accessed { url.stopAccessingSecurityScopedResource() }
                    }
                    if let imported = store.importPDF(from: url) {
                        pendingOpenNoteID = imported.id
                    }
                }
        }
    }
}
