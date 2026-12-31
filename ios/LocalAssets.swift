// Folio iOS — GPL-3.0. Serve only the immutable resources inside the application.
// A stable loopback origin gives module workers, fetch and IndexedDB the same
// semantics as the web edition. No documents, bookmarks or API endpoints here.
import Foundation
import Network

final class LocalAssets {
    private let queue = DispatchQueue(label: "folio.assets", qos: .userInitiated)
    private let bundle: URL
    private var files: [String: Int] = [:]
    private var startup: [String: Data] = [:]

    init(bundle: URL = Bundle.main.bundleURL) { self.bundle = bundle }

    // Only signed, build-indexed assets are addressable. Do not compare the
    // textual spelling of absolute sandbox URLs or convert them back to URLs.
    private func readAsset(_ key: String) throws -> Data {
        if let data = startup[key] { return data }
        guard let size = files[key] else { throw CocoaError(.fileNoSuchFile) }
        let path = (bundle.path as NSString).appendingPathComponent("Web/" + key)
        let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: path, isDirectory: false))
        defer { try? handle.close() }
        let bytes = try handle.readToEnd() ?? Data()
        guard bytes.count == size else { throw CocoaError(.fileReadCorruptFile) }
        return bytes
    }

    private func prepare() throws {
        startup.removeAll()
        activity = "read FolioWeb.json"
        let index = try Data(contentsOf: bundle.appendingPathComponent("FolioWeb.json"))
        files = try JSONDecoder().decode([String: Int].self, from: index)
        guard files.keys.allSatisfy({ key in
            !key.contains("\0") && !key.contains("\\") &&
                key.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
                    !$0.isEmpty && !$0.hasPrefix(".")
                }
        }) else { throw CocoaError(.fileReadCorruptFile) }
        for key in ["index.html", "js/main.js"] {
            activity = "read " + key
            let data = try readAsset(key)
            guard !data.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
            startup[key] = data
        }
    }

    private var listener: NWListener?
    private var activity = "idle"
    private var served = 0
    private var errors = 0
    private var lastMissing = ""
    func snapshot(_ receive: @escaping (String) -> Void) {
        queue.async { [self] in
            let summary = "HTTP \(activity) · OK \(served) · 404 \(errors) \(lastMissing)"
            DispatchQueue.main.async { receive(summary) }
        }
    }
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
            for conn in connections.values { conn.cancel() }
            connections.removeAll()
            served = 0
            errors = 0
            lastMissing = ""
            activity = "starting"
            do {
                try prepare()
                activity = "binding"
            } catch {
                DispatchQueue.main.async { result(.failure(error)) }
                return
            }
            let key = "folio.local.port"
            let saved = UserDefaults.standard.integer(forKey: key)
            let port = UInt16(exactly: saved).flatMap { NWEndpoint.Port(rawValue: $0) } ?? .any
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
                        guard let bound = server.port, bound.rawValue != 0 else {
                            self.activity = "no port"
                            server.cancel()
                            DispatchQueue.main.async { result(.failure(URLError(.cannotConnectToHost))) }
                            return
                        }
                        self.activity = "listening"
                        UserDefaults.standard.set(Int(bound.rawValue), forKey: key)
                        let url = URL(string: "http://127.0.0.1:\(bound.rawValue)/\(self.route)/index.html?dev")!
                        DispatchQueue.main.async { result(.success(url)) }
                    case .waiting(let error):
                        self.activity = "waiting \(error.errorCode)"
                    case .failed(let error):
                        self.activity = "failed \(error.errorCode)"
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
                  lines.contains(where: {
                    let pair = $0.split(separator: ":", maxSplits: 1)
                    return pair.count == 2 && pair[0].lowercased() == "host" &&
                        pair[1].trimmingCharacters(in: .whitespaces) == "127.0.0.1:\(port)"
                  }),
                  let path = fields[1].split(separator: "?").first?.removingPercentEncoding,
                  path.hasPrefix("/\(self.route)/"), !path.contains("\0"), !path.contains("\\"),
                  !path.split(separator: "/").contains("..") else { self.lastMissing = "request"; self.missing(conn); return }
            let key = String(path.dropFirst(self.route.count + 2))
            guard self.files[key] != nil else {
                self.lastMissing = "not indexed"
                self.missing(conn)
                return
            }
            let contents: Data
            do {
                contents = try self.readAsset(key)
            } catch {
                self.lastMissing = "read " + key + " (" + String((error as NSError).code) + ")"
                self.missing(conn)
                return
            }
            self.served += 1
            let mime = self.types[(key as NSString).pathExtension.lowercased()] ?? "application/octet-stream"
            let header = "HTTP/1.1 200 OK\r\nContent-Type: \(mime)\r\nContent-Length: \(contents.count)\r\nCache-Control: private, max-age=31536000, immutable\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
            conn.send(content: Data(header.utf8), isComplete: false, completion: .idempotent)
            conn.send(content: fields[0] == "HEAD" ? Data() : contents, completion: .contentProcessed { _ in conn.cancel() })
        }
    }

    private func missing(_ conn: NWConnection) {
        errors += 1
        let msg = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(msg.utf8), completion: .contentProcessed { _ in conn.cancel() })
    }
}
