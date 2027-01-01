#if os(macOS)
    import CryptoKit
    import Foundation

    /// A private, foreground-only relay. Cumulus does not bundle, download,
    /// upgrade or remove a tunnel-client installation. Always check the
    /// selected executable before passing a runtime credential to it.
    public enum TunnelPlan {
        public enum Issue: Error { case input, source, helper, launch }
        public static let version = "0.0.23"
        #if arch(arm64)
            public static let architecture = "arm64"
            static let digest = "3f155c955bc34a52bcb4bca567396d82838c69b68ecf6e89c4657008b6900eb7"
        #elseif arch(x86_64)
            public static let architecture = "amd64"
            static let digest = "370460371b4b6cc9581dce4a6e077741762f63ea3d9bfbb5c256fb48204d9876"
        #else
            #error("Check the tunnel helper for this architecture before enabling it.")
        #endif

        public static func accepts(id: String, credential: String) -> Bool {
            let suffix = id.dropFirst("tunnel_".count)
            return id.hasPrefix("tunnel_") && (12...128).contains(suffix.utf8.count)
                && suffix.utf8.allSatisfy {
                    (97...122).contains($0) || (65...90).contains($0) || (48...57).contains($0) || $0 == 95 || $0 == 45
                }
                && (24...1024).contains(credential.utf8.count)
                && !credential.lowercased().contains("admin-")
                && credential.utf8.allSatisfy { (33...126).contains($0) }
        }

        public static func checkedHelper(_ file: URL) throws -> URL {
            guard file.isFileURL, file.lastPathComponent == "tunnel-client" else { throw Issue.helper }
            let target = file.standardizedFileURL.resolvingSymlinksInPath()
            let values = try target.resourceValues(forKeys: [.isRegularFileKey, .isExecutableKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isExecutable == true,
                  let count = values.fileSize, (1...140_000_000).contains(count)
            else { throw Issue.helper }
            let handle = try FileHandle(forReadingFrom: target)
            defer { try? handle.close() }
            var hash = SHA256()
            var size = 0
            while let data = try handle.read(upToCount: 1_048_576), !data.isEmpty {
                size += data.count
                guard size <= count else { throw Issue.helper }
                hash.update(data: data)
            }
            guard size == count,
                  hash.finalize().map({ String(format: "%02x", $0) }).joined() == digest
            else { throw Issue.helper }
            return target
        }

        /// Only an unadorned, loopback-only random health port is permitted.
        public static func readiness(_ base: String) -> URL? {
            let prefix = "http://127.0.0.1:"
            let value = base.trimmingCharacters(in: .whitespacesAndNewlines)
            guard value.hasPrefix(prefix), let port = UInt16(value.dropFirst(prefix.count)),
                  port >= 1024, value == prefix + String(port) else { return nil }
            return URL(string: value + "/readyz")
        }

        static func arguments(id: String, health: URL, personal: Bool) -> [String] {
            let option = personal ? "--chatgpt-personal" : "--agent-demo"
            return [
                "run", "--control-plane.base-url", "https://api.openai.com",
                "--control-plane.api-key", "file:/dev/stdin", "--control-plane.tunnel-id", id,
                "--health.listen-addr", "127.0.0.1:0", "--health.url-file", health.path,
                "--mcp.command", "command=./Kontur \(option),channel=main",
                "--mcp.stdio-failure-policy", "exit", "--admin-ui.enabled=false",
                "--log.format", "json", "--log.level", "warn",
            ]
        }

        /// Construct a fixed executable plan. The helper receives the
        /// credential via a prefilled, closed pipe. Neither its command line,
        /// its environment nor a YAML file contains the credential.
        public static func launch(helper: URL, id: String, credential: String, personal: Bool,
                                  directory: URL, stopped: @escaping @Sendable () -> Void) throws -> Process {
            guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else { throw Issue.source }
            let worker = try prepared(helper: helper, id: id, credential: credential, personal: personal,
                                      directory: directory, executable: executable, stopped: stopped)
            do { try worker.run() } catch { throw Issue.launch }
            return worker
        }

        static func prepared(helper: URL, id: String, credential: String, personal: Bool,
                             directory: URL, executable: URL, stopped: @escaping @Sendable () -> Void) throws -> Process {
            guard accepts(id: id, credential: credential) else { throw Issue.input }
            guard executable.lastPathComponent == "Kontur", executable.isFileURL, directory.isFileURL else {
                throw Issue.source
            }
            let pipe = Pipe()
            try pipe.fileHandleForWriting.write(contentsOf: Data((credential + "\n").utf8))
            try pipe.fileHandleForWriting.close()
            let worker = Process()
            worker.currentDirectoryURL = executable.deletingLastPathComponent()
            worker.environment = [
                "PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory(),
                "XDG_CONFIG_HOME": directory.path, "XDG_CACHE_HOME": directory.path,
            ]
            worker.standardInput = pipe.fileHandleForReading
            worker.standardOutput = FileHandle.nullDevice
            worker.standardError = FileHandle.nullDevice
            worker.arguments = arguments(id: id, health: directory.appendingPathComponent("health"), personal: personal)
            worker.terminationHandler = { _ in stopped() }
            worker.executableURL = try checkedHelper(helper)
            return worker
        }
    }
#endif
