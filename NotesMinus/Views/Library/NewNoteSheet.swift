import SwiftUI

struct NewNoteSheet: View {
    let folders: [Folder]
    let initialFolderID: UUID?
    let onCreate: (String, UUID?, PaperTemplate, PaperTheme, PageOrientation) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var title: String = ""
    @State private var selectedFolderID: UUID?
    @State private var template: PaperTemplate = .lined
    @State private var theme: PaperTheme = .white
    @State private var orientation: PageOrientation = .portrait

    init(
        folders: [Folder],
        initialFolderID: UUID?,
        defaultTemplate: PaperTemplate = .lined,
        defaultTheme: PaperTheme = .white,
        defaultOrientation: PageOrientation = .portrait,
        onCreate: @escaping (String, UUID?, PaperTemplate, PaperTheme, PageOrientation) -> Void
    ) {
        self.folders = folders
        self.initialFolderID = initialFolderID
        self.onCreate = onCreate
        _selectedFolderID = State(initialValue: initialFolderID)
        _template = State(initialValue: defaultTemplate)
        _theme = State(initialValue: defaultTheme)
        _orientation = State(initialValue: defaultOrientation)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Title & Location") {
                    TextField("Untitled Note", text: $title)

                    if !folders.isEmpty {
                        Picker("Folder", selection: $selectedFolderID) {
                            Text("None").tag(UUID?.none)
                            ForEach(folders) { folder in
                                Text(folder.name).tag(UUID?.some(folder.id))
                            }
                        }
                    }
                }

                Section("Paper Template") {
                    Picker("Pattern", selection: $template) {
                        ForEach(PaperTemplate.allCases) { item in
                            Label(item.displayName, systemImage: item.systemImage).tag(item)
                        }
                    }

                    Picker("Color", selection: $theme) {
                        ForEach(PaperTheme.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Orientation", selection: $orientation) {
                        ForEach(PageOrientation.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("New Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        onCreate(title, selectedFolderID, template, theme, orientation)
                        dismiss()
                    }
                }
            }
        }
    }
}
