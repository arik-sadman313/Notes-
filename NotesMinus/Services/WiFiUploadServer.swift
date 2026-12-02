import Foundation
import UIKit
import Network
import Darwin

@MainActor
final class WiFiUploadServer: ObservableObject {
    @Published private(set) var isRunning = false
    @Published private(set) var serverURLString: String?
    @Published private(set) var uploadedFilesLog: [String] = []
    @Published var errorMessage: String?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "NotesMinus.WiFiUploadServer")
    private weak var store: LibraryStore?
    private var targetFolderID: UUID?

    func start(store: LibraryStore, folderID: UUID?) {
        startInternal(store: store, folderID: folderID, port: NWEndpoint.Port(integerLiteral: 8089), allowFallbackPort: true)
    }

    private func startInternal(store: LibraryStore, folderID: UUID?, port: NWEndpoint.Port, allowFallbackPort: Bool) {
        stop()
        self.store = store
        self.targetFolderID = folderID

        do {
            let params = NWParameters.tcp
            let listener = try NWListener(using: params, on: port)
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        let actualPort = listener.port?.rawValue ?? 8089
                        let ip = Self.localWiFiIPAddress() ?? "localhost"
                        self.serverURLString = "http://\(ip):\(actualPort)"
                    case .failed(let err):
                        if allowFallbackPort {
                            self.startInternal(store: store, folderID: folderID, port: .any, allowFallbackPort: false)
                        } else {
                            self.errorMessage = "Wi-Fi server failed: \(err.localizedDescription)"
                            self.isRunning = false
                        }
                    case .cancelled:
                        self.isRunning = false
                    default:
                        break
                    }
                }
            }
            listener.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn)
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            if allowFallbackPort {
                startInternal(store: store, folderID: folderID, port: .any, allowFallbackPort: false)
            } else {
                errorMessage = "Could not start Wi-Fi server: \(error.localizedDescription)"
            }
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        serverURLString = nil
    }

    private nonisolated func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveHTTPRequest(on: connection, buffer: Data())
    }

    private nonisolated func receiveHTTPRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let data { accumulated.append(data) }

            if let headerRange = accumulated.range(of: Data("\r\n\r\n".utf8)) {
                let headerData = accumulated[..<headerRange.lowerBound]
                let headerStr = String(data: headerData, encoding: .utf8) ?? ""
                let firstLine = headerStr.components(separatedBy: "\r\n").first ?? ""
                let method = firstLine.split(separator: " ").first.map(String.init) ?? "GET"
                let contentLength = Self.parseContentLength(from: headerStr)
                let bodyStart = headerRange.upperBound
                let currentBodyCount = accumulated.count - bodyStart

                let ready: Bool
                if method == "GET" || method == "HEAD" {
                    ready = true
                } else if let contentLength {
                    ready = currentBodyCount >= contentLength
                } else {
                    ready = isComplete
                }

                if ready {
                    let bodyData: Data
                    if let contentLength {
                        bodyData = Data(accumulated[bodyStart..<min(accumulated.count, bodyStart + contentLength)])
                    } else {
                        bodyData = Data(accumulated[bodyStart...])
                    }
                    self.processHTTPRequest(header: headerStr, body: bodyData, on: connection)
                    return
                }
            }

            if isComplete || error != nil {
                connection.cancel()
                return
            }
            self.receiveHTTPRequest(on: connection, buffer: accumulated)
        }
    }

    private nonisolated func processHTTPRequest(header: String, body: Data, on connection: NWConnection) {
        let firstLine = header.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.split(separator: " ")
        let method = parts.first.map(String.init) ?? "GET"
        let path = parts.dropFirst().first.map(String.init) ?? "/"

        if method == "GET" && path == "/" {
            let html = Self.uploadHTMLPage()
            sendResponse(status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8), on: connection)
            return
        }

        if method == "POST" && path == "/upload" {
            guard let boundary = Self.parseMultipartBoundary(from: header),
                  let (filename, fileData) = Self.extractUploadedFile(from: body, boundary: boundary) else {
                sendResponse(status: "400 Bad Request", contentType: "application/json", body: Data("{\"ok\":false}".utf8), on: connection)
                return
            }

            Task { @MainActor [weak self] in
                guard let self, let store = self.store else {
                    connection.cancel()
                    return
                }
                let cleanName = (filename as NSString).lastPathComponent
                let ext = (cleanName as NSString).pathExtension.lowercased()
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("\(UUID().uuidString)_\(cleanName)")
                var success = false

                if ext == "pdf" {
                    do {
                        try fileData.write(to: tempURL, options: .atomic)
                        if store.importPDF(from: tempURL, folderID: self.targetFolderID) != nil {
                            self.uploadedFilesLog.insert("Imported PDF: \(cleanName)", at: 0)
                            success = true
                        }
                    } catch {
                        success = false
                    }
                    try? FileManager.default.removeItem(at: tempURL)
                } else if let uiImage = UIImage(data: fileData) {
                    let note = store.createNote(
                        title: (cleanName as NSString).deletingPathExtension,
                        folderID: self.targetFolderID,
                        template: .blank,
                        theme: .white
                    )
                    if let savedName = store.saveImageAsset(fileData, for: note.id) {
                        var pages = store.loadPages(for: note.id)
                        if !pages.isEmpty {
                            let maxW = pages[0].width - 80
                            let maxH = pages[0].height - 120
                            let imgAspect = max(0.15, uiImage.size.height / max(1, uiImage.size.width))
                            var targetW = min(maxW, max(120, uiImage.size.width))
                            var targetH = targetW * imgAspect
                            if targetH > maxH {
                                targetH = maxH
                                targetW = targetH / imgAspect
                            }
                            let x = (pages[0].width - targetW) * 0.5
                            let y = max(40, (pages[0].height - targetH) * 0.35)
                            pages[0].images.append(ImageAnnotation(filename: savedName, x: x, y: y, width: targetW, height: targetH))
                            store.savePages(pages, for: note.id)
                        }
                        self.uploadedFilesLog.insert("Imported Image Note: \(cleanName)", at: 0)
                        success = true
                    } else {
                        store.permanentlyDeleteNote(id: note.id)
                    }
                }

                if success {
                    self.sendResponse(status: "200 OK", contentType: "application/json", body: Data("{\"ok\":true}".utf8), on: connection)
                } else {
                    self.sendResponse(status: "400 Bad Request", contentType: "application/json", body: Data("{\"ok\":false}".utf8), on: connection)
                }
            }
            return
        }

        sendResponse(status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8), on: connection)
    }

    private nonisolated func sendResponse(status: String, contentType: String, body: Data, on connection: NWConnection) {
        let headers = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(headers.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - HTTP Parsing Helpers

    private nonisolated static func parseContentLength(from header: String) -> Int? {
        for line in header.components(separatedBy: "\r\n") {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                let val = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                return Int(val)
            }
        }
        return nil
    }

    private nonisolated static func parseMultipartBoundary(from header: String) -> String? {
        for line in header.components(separatedBy: "\r\n") {
            if line.lowercased().hasPrefix("content-type:"),
               let range = line.range(of: "boundary=") {
                return String(line[range.upperBound...])
                    .trimmingCharacters(in: CharacterSet(charactersIn: " \";"))
            }
        }
        return nil
    }

    private nonisolated static func extractUploadedFile(from body: Data, boundary: String) -> (String, Data)? {
        let boundaryMarker = Data("--\(boundary)".utf8)
        let parts = splitData(body, separator: boundaryMarker)
        for part in parts {
            guard let headerEnd = part.range(of: Data("\r\n\r\n".utf8)) else { continue }
            let headerStr = String(data: part[..<headerEnd.lowerBound], encoding: .utf8) ?? ""
            guard let fnRange = headerStr.range(of: "filename=\"") else { continue }
            let rest = headerStr[fnRange.upperBound...]
            guard let endQuote = rest.firstIndex(of: "\"") else { continue }
            let filename = String(rest[..<endQuote])
            guard !filename.isEmpty else { continue }

            var fileBytes = part[headerEnd.upperBound...]
            if fileBytes.suffix(2) == Data("\r\n".utf8) {
                fileBytes = fileBytes.dropLast(2)
            }
            return (filename, Data(fileBytes))
        }
        return nil
    }

    private nonisolated static func splitData(_ data: Data, separator: Data) -> [Data] {
        var chunks: [Data] = []
        var searchStart = data.startIndex
        while searchStart < data.endIndex,
              let found = data.range(of: separator, in: searchStart..<data.endIndex) {
            if found.lowerBound > searchStart {
                chunks.append(Data(data[searchStart..<found.lowerBound]))
            }
            searchStart = found.upperBound
        }
        if searchStart < data.endIndex {
            chunks.append(Data(data[searchStart..<data.endIndex]))
        }
        return chunks
    }

    private static func localWiFiIPAddress() -> String? {
        var address: String?
        var fallback: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: firstAddr, next: { $0.pointee.ifa_next }) {
            let interface = ptr.pointee
            let addrFamily = interface.ifa_addr.pointee.sa_family
            let flags = Int32(interface.ifa_flags)
            let isUp = (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING)
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            if addrFamily == UInt8(AF_INET) && isUp && !isLoopback {
                let name = String(cString: interface.ifa_name)
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(interface.ifa_addr, socklen_t(interface.ifa_addr.pointee.sa_len),
                            &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST)
                let ip = String(cString: hostname)
                if name == "en0" || name == "en1" {
                    address = ip
                    break
                } else if fallback == nil {
                    fallback = ip
                }
            }
        }
        return address ?? fallback
    }

    private nonisolated static func uploadHTMLPage() -> String {
        """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <title>Notes- Wi-Fi Import</title>
        <style>
          body{font-family:-apple-system,BlinkMacSystemFont,sans-serif;max-width:560px;margin:48px auto;padding:0 20px;background:#f5f5f7;color:#1d1d1f}
          .card{background:#fff;border-radius:18px;padding:32px;box-shadow:0 8px 24px rgba(0,0,0,.08);text-align:center}
          .drop{border:2px dashed #007aff;border-radius:14px;padding:42px 20px;margin:20px 0;cursor:pointer;background:#f7faff}
          #status{margin-top:16px;font-size:14px;color:#3a3a3c;text-align:left}
        </style>
        </head>
        <body>
          <div class="card">
            <h2>Notes- Wi-Fi Transfer</h2>
            <p>Drop PDFs or images below to import them straight into your library.</p>
            <div class="drop" id="drop" onclick="document.getElementById('file').click()">
              <strong>Click or Drag Files Here</strong><br><small>Supports PDF, PNG, JPG</small>
            </div>
            <input id="file" type="file" accept=".pdf,image/*" multiple hidden>
            <div id="status"></div>
          </div>
          <script>
            const st=document.getElementById('status'), inp=document.getElementById('file'), drop=document.getElementById('drop');
            async function uploadFiles(files){
              for(const f of files){
                const fd=new FormData(); fd.append('file',f,f.name);
                const p=document.createElement('div'); p.textContent='Uploading '+f.name+'...'; st.prepend(p);
                const r=await fetch('/upload',{method:'POST',body:fd});
                p.textContent=(r.ok?'✓ Imported ':'✗ Failed ')+f.name;
              }
            }
            inp.onchange=()=>uploadFiles(inp.files);
            drop.ondragover=e=>e.preventDefault();
            drop.ondrop=e=>{e.preventDefault();uploadFiles(e.dataTransfer.files);};
          </script>
        </body>
        </html>
        """
    }
}
