import Foundation
import Security

/// Registration requires an explicit button press in the standalone app.
/// Invoke only the signed desktop CLI, with fixed arguments and no shell.
enum LocalPlugin {
    static var source: URL? {
        guard let resource = Bundle.main.resourceURL else { return nil }
        let root = resource.appendingPathComponent("KonturMarketplace")
        guard
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent(".agents/plugins/marketplace.json").path),
            FileManager.default.isExecutableFile(
                atPath: root.appendingPathComponent("plugins/kontur/bin/Kontur").path)
        else { return nil }
        return root
    }
    static var executable: URL? {
        let name = "Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
        for app in ["ChatGPT", "Codex"] {
            let url = URL(fileURLWithPath: "/Applications/" + app + ".app/" + name)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        return nil
    }
    static func trusted(_ url: URL) -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let flags = SecCSFlags(rawValue: 0)
        let rule = #"anchor apple generic and identifier "codex" and certificate leaf[subject.OU] = "2DC432GLL2""#
        guard SecStaticCodeCreateWithPath(url as CFURL, flags, &code) == errSecSuccess, let code,
            SecRequirementCreateWithString(rule as CFString, flags, &requirement) == errSecSuccess, let requirement
        else { return false }
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }

    enum Outcome: String, Sendable {
        case success =
            "Installiert. ChatGPT Desktop neu öffnen und Cumulus in einem neuen Chat auswählen. Die verbundene Sitzung findest du oben in der Mac-Menüleiste."
        case conflict = "Eine andere Quelle verwendet bereits diesen Namen. Sie wurde beibehalten."
        case unavailable =
            "Der integrierte Installer ist hier nicht verfügbar. Du kannst die lokale MCP-Konfiguration verwenden."
        case failed = "Die Installation wurde nicht bestätigt. Prüfe die lokalen Plugin-Quellen in ChatGPT Desktop."
        case registered =
            "Quelle registriert. Öffne ChatGPT Desktop und wähle unter Plugins die lokale Quelle „Cumulus for Mac“ aus."
    }
    private static func run(_ cli: URL, _ arguments: [String]) -> Data? {
        let task = Process()
        let out = Pipe()
        task.executableURL = cli
        task.arguments = arguments
        task.currentDirectoryURL = FileManager.default.temporaryDirectory
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = out
        task.standardError = FileHandle.nullDevice
        task.environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory(),
        ]
        do {
            try task.run()
            DispatchQueue.global().asyncAfter(deadline: .now() + 60) {
                if task.isRunning { task.terminate() }
            }
            var data = Data()
            while true {
                let chunk = out.fileHandleForReading.availableData
                if chunk.isEmpty { break }
                if data.count + chunk.count > 1_000_000 {
                    task.terminate()
                    return nil
                }
                data.append(chunk)
            }
            task.waitUntilExit()
            return task.terminationStatus == 0 ? data : nil
        } catch { return nil }
    }
    private static func sources(_ cli: URL) -> [URL]? {
        guard let data = run(cli, ["plugin", "marketplace", "list", "--json"]),
            let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let list = body["marketplaces"] as? [[String: Any]]
        else { return nil }
        let matches = list.filter { ($0["name"] as? String) == "kontur-local" }
        return matches.map { item in
            guard let root = item["root"] as? String, let source = item["marketplaceSource"] as? [String: Any],
                source["sourceType"] as? String == "local"
            else { return URL(fileURLWithPath: "/") }
            return URL(fileURLWithPath: root).resolvingSymlinksInPath()
        }
    }
    private static func matches(_ folder: URL, installed: URL, personal: Bool) -> Bool {
        let skill = personal ? "cumulus-workspace" : "optimize-money"
        let files = ["bin/Kontur", "plugin.json", "mcp.json", "skills/" + skill + "/SKILL.md"]
        let manager = FileManager.default
        let actual = installed.resolvingSymlinksInPath()
        guard manager.isExecutableFile(atPath: actual.appendingPathComponent("bin/Kontur").path) else { return false }
        return files.allSatisfy { name in
            let copy = actual.appendingPathComponent(name)
            return copy.path == copy.resolvingSymlinksInPath().path
                && (try? copy.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
                && manager.contentsEqual(atPath: folder.appendingPathComponent(name).path, andPath: copy.path)
        }
    }

    /// The original reader remains read-only. Adding the workspace is a
    /// separate action and it always launches without a grant.
    static func install(personal: Bool = false) -> Outcome {
        guard let cli = executable, let root = source?.resolvingSymlinksInPath(), trusted(cli),
            !root.path.contains("/AppTranslocation/")
        else { return .unavailable }
        let name = personal ? "cumulus-workspace" : "kontur"
        let identifier = name + "@kontur-local"
        let folder = root.appendingPathComponent("plugins/" + name)
        guard matches(folder, installed: folder, personal: personal) else { return .unavailable }
        guard let existing = sources(cli) else { return .failed }
        if existing.isEmpty {
            guard run(cli, ["plugin", "marketplace", "add", root.path]) != nil else { return .failed }
        }
        guard let confirmed = sources(cli), confirmed.count == 1, confirmed.first?.path == root.path else {
            return .conflict
        }
        guard let data = run(cli, ["plugin", "add", identifier, "--json"]),
            let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            result["pluginId"] as? String == identifier, let path = result["installedPath"] as? String,
            path.hasPrefix("/"), matches(folder, installed: URL(fileURLWithPath: path), personal: personal)
        else { return .registered }
        return .success
    }
}
