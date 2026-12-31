// Run on macOS with the unpacked Folio.app from a device build.
import Foundation

@main
struct AssetCheck {
    static func main() {
        precondition(CommandLine.arguments.count == 2)
        let bundle = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let service = LocalAssets(bundle: bundle)
        let session = URLSession(configuration: .ephemeral)
        service.start { result in
            guard case .success(let home) = result else {
                print("Startup failed:", result)
                exit(1)
            }
            // Use a background task for HTTP while the listener and main queue remain free.
            Task {
                do {
                    let json = try Data(contentsOf: bundle.appendingPathComponent("FolioWeb.json"))
                    let manifest = try JSONDecoder().decode([String:Int].self, from: json)
                    let root = home.deletingLastPathComponent()
                    func check(_ url: URL, _ key: String) async throws {
                        let (data, response) = try await session.data(from: url)
                        let expected = try Data(contentsOf: bundle.appendingPathComponent("Web/" + key))
                        guard (response as? HTTPURLResponse)?.statusCode == 200,
                              data == expected, manifest[key] == data.count else {
                            print("Mismatch:", key, response)
                            exit(1)
                        }
                        if key == "index.html" { precondition(response.mimeType == "text/html") }
                        if key.hasSuffix(".js") || key.hasSuffix(".mjs") {
                            precondition(response.mimeType == "text/javascript")
                        }
                    }
                    try await check(home, "index.html")
                    for key in manifest.keys.sorted() {
                        try await check(root.appendingPathComponent(key), key)
                    }
                    let (_, missing) = try await session.data(from: root.appendingPathComponent("not-in-bundle.txt"))
                    precondition((missing as? HTTPURLResponse)?.statusCode == 404)
                    withExtendedLifetime(service) {
                        print("OK: index.html?dev, all \(manifest.count) packaged files, module types and missing-file response")
                        exit(0)
                    }
                } catch {
                    print("Test failed:", error)
                    exit(1)
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) { exit(2) }
        dispatchMain()
    }
}
