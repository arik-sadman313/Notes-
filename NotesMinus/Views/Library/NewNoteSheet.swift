import SwiftUI

struct NewNoteSheet: View {
    let folders: [Folder]
    let initialFolderID: UUID?
    let onCreate: (String, UUID?, PaperTemplate, PaperTheme, PageOrientation) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var title: String = ""
    @State private var selectedFolderID: UUID?
    @State private var template: PaperTemplate
    @State private var theme: PaperTheme
    @State private var orientation: PageOrientation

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
                        .accessibilityIdentifier("newNote.titleField")

                    if !folders.isEmpty {
                        Picker("Folder", selection: $selectedFolderID) {
                            Text("All Notes (No Folder)").tag(UUID?.none)
                            ForEach(folders) { folder in
                                Label(folder.name, systemImage: "folder.fill")
                                    .tag(UUID?.some(folder.id))
                            }
                        }
                    }
                }

                Section("Paper Theme & Size") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(PaperTheme.allCases) { item in
                                Button {
                                    theme = item
                                } label: {
                                    VStack(spacing: 4) {
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(Color(UIColor(hex: item.backgroundHex)))
                                            .frame(width: 52, height: 36)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8)
                                                    .stroke(theme == item ? Color.accentColor : Color.secondary.opacity(0.35), lineWidth: theme == item ? 2.5 : 1)
                                            )
                                        Text(item.displayName)
                                            .font(.caption2)
                                            .foregroundStyle(.primary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    Picker("Orientation", selection: $orientation) {
                        ForEach(PageOrientation.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Paper Template") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 84, maximum: 108), spacing: 10)], spacing: 12) {
                        ForEach(PaperTemplate.allCases) { item in
                            Button {
                                template = item
                            } label: {
                                VStack(spacing: 5) {
                                    PaperTemplatePreviewThumbnail(template: item, theme: theme)
                                        .frame(height: 102)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(template == item ? Color.accentColor : Color.clear, lineWidth: 2.5)
                                        )
                                    Text(item.displayName)
                                        .font(.caption2.weight(template == item ? .bold : .medium))
                                        .foregroundStyle(template == item ? Color.accentColor : .primary)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .navigationTitle("New Notebook")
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
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("newNote.createButton")
                }
            }
        }
    }
}
