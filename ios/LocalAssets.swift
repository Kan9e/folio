// Folio iOS — GPL-3.0. Serve only the immutable resources inside the application.
// A stable loopback origin gives module workers, fetch and IndexedDB the same
// semantics as the web edition. No documents, bookmarks or API endpoints here.
import Foundation
import Network

final class LocalAssets {
    private let queue = DispatchQueue(label: "folio.assets", qos: .userInitiated)
    private let root = Bundle.main.bundleURL.appendingPathComponent("Web", isDirectory: true)
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    // Reuse a cache namespace until the bundled resources change.
    private let route: String = {
        let defaults = UserDefaults.standard
        let version = Bundle.main.object(forInfoDictionaryKey: "FolioAssets") as? String ?? UUID().uuidString
        if defaults.string(forKey: "folio.web.version") == version,
           let route = defaults.string(forKey: "folio.web.path"), UUID(uuidString: route) != nil { return route }
        let route = UUID().uuidString
        defaults.set(route, forKey: "folio.web.path")
        defaults.set(version, forKey: "folio.web.version")
        return route
    }()
    private let types = ["html":"text/html", "css":"text/css", "js":"text/javascript",
                         "mjs":"text/javascript", "json":"application/json", "webmanifest":"application/manifest+json",
                         "png":"image/png", "webp":"image/webp", "jpg":"image/jpeg", "svg":"image/svg+xml",
                         "woff2":"font/woff2", "woff":"font/woff", "otf":"font/otf", "ttf":"font/ttf",
                         "txt":"text/plain", "wasm":"application/wasm", "gz":"application/gzip"]

    func start(_ result: @escaping (Result<URL, Error>) -> Void) {
        queue.async { [self] in
            listener?.cancel()
            let key = "folio.local.port"
            let saved = UserDefaults.standard.integer(forKey: key)
            let port = NWEndpoint.Port(rawValue: UInt16(saved)) ?? .any
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
            parameters.acceptLocalOnly = true
            do {
                let server = try NWListener(using: parameters)
                listener = server
                server.stateUpdateHandler = { [weak self, weak server] state in
                    guard let self, let server, self.listener === server else { return }
                    switch state {
                    case .ready:
                        guard let bound = server.port else { return }
                        UserDefaults.standard.set(Int(bound.rawValue), forKey: key)
                        let url = URL(string: "http://127.0.0.1:\(bound.rawValue)/\(self.route)/index.html?dev")!
                        DispatchQueue.main.async { result(.success(url)) }
                    case .failed(let error):
                        server.cancel()
                        DispatchQueue.main.async { result(.failure(error)) }
                    default: break
                    }
                }
                server.newConnectionHandler = { [weak self, weak server] conn in
                    guard let self, let port = server?.port, self.connections.count < 64 else { conn.cancel(); return }
                    let id = ObjectIdentifier(conn)
                    self.connections[id] = conn
                    conn.stateUpdateHandler = { [weak self] state in
                        switch state {
                        case .failed, .cancelled: self?.connections[id] = nil
                        default: break
                        }
                    }
                    conn.start(queue: self.queue)
                    self.queue.asyncAfter(deadline: .now() + 20) { [weak conn] in conn?.cancel() }
                    self.read(conn, port.rawValue, Data())
                }
                server.start(queue: queue)
            } catch { DispatchQueue.main.async { result(.failure(error)) } }
        }
    }

    private func read(_ conn: NWConnection, _ port: UInt16, _ pending: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] bytes, _, end, error in
            guard let self, let bytes, error == nil, pending.count + bytes.count <= 32768 else { conn.cancel(); return }
            var data = pending
            data.append(bytes)
            guard let range = data.range(of: Data("\r\n\r\n".utf8)) else {
                if end { conn.cancel() } else { self.read(conn, port, data) }
                return
            }
            let lines = String(decoding: data[..<range.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            let fields = lines[0].split(separator: " ")
            guard fields.count == 3, fields[0] == "GET" || fields[0] == "HEAD",
                  lines.contains(where: { $0.lowercased() == "host: 127.0.0.1:\(port)" }),
                  let path = fields[1].split(separator: "?").first?.removingPercentEncoding,
                  path.hasPrefix("/\(self.route)/"), !path.contains("\0"), !path.contains("\\"),
                  !path.split(separator: "/").contains("..") else { self.missing(conn); return }
            let file = self.root.appendingPathComponent(String(path.dropFirst(self.route.count + 2)))
            guard file.standardizedFileURL.path.hasPrefix(self.root.path + "/"),
                  let contents = try? Data(contentsOf: file, options: .mappedIfSafe) else { self.missing(conn); return }
            let mime = self.types[file.pathExtension.lowercased()] ?? "application/octet-stream"
            let header = "HTTP/1.1 200 OK\r\nContent-Type: \(mime)\r\nContent-Length: \(contents.count)\r\nCache-Control: private, max-age=31536000, immutable\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
            conn.send(content: Data(header.utf8), isComplete: false, completion: .idempotent)
            conn.send(content: fields[0] == "HEAD" ? Data() : contents, completion: .contentProcessed { _ in conn.cancel() })
        }
    }

    private func missing(_ conn: NWConnection) {
        let msg = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(msg.utf8), completion: .contentProcessed { _ in conn.cancel() })
    }
}
