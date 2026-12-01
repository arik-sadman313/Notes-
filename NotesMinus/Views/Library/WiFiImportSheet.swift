import SwiftUI

struct WiFiImportSheet: View {
    @EnvironmentObject private var store: LibraryStore
    let targetFolderID: UUID?

    @StateObject private var server = WiFiUploadServer()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "wifi")
                    .font(.system(size: 48))
                    .foregroundStyle(server.isRunning ? Color.accentColor : .secondary)
                    .padding(.top, 16)

                Text("Import from Computer (Wi-Fi)")
                    .font(.title3.weight(.semibold))

                Text("Keep your iPad/iPhone and computer on the same Wi-Fi network, then open this address in your computer's browser:")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                if let urlString = server.serverURLString {
                    Text(urlString)
                        .font(.system(.title3, design: .monospaced).weight(.bold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                        .textSelection(.enabled)
                } else {
                    ProgressView("Starting local server...")
                }

                if let err = server.errorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if !server.uploadedFilesLog.isEmpty {
                    List {
                        Section("Imported This Session") {
                            ForEach(server.uploadedFilesLog, id: \.self) { entry in
                                Label(entry, systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                } else {
                    Spacer()
                }
            }
            .padding()
            .navigationTitle("Wi-Fi Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                server.start(store: store, folderID: targetFolderID)
            }
            .onDisappear {
                server.stop()
            }
        }
    }
}
