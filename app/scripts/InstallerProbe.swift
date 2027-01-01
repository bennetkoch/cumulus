import Foundation

@main enum Probe {
    static func main() {
        let e = ProcessInfo.processInfo.environment
        let url = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath()
        guard let scope = e["KONTUR_INSTALL_LAB"],
            URL(fileURLWithPath: scope).resolvingSymlinksInPath().path == url.path,
            scope.contains("/.build/installer-test."), scope.hasSuffix("/home"),
            FileManager.default.fileExists(atPath: scope + "/.kontur-disposable"),
            let plugin = LocalPlugin.source, plugin.path.contains("/.build/installer-test."),
            let cli = LocalPlugin.executable, LocalPlugin.trusted(cli)
        else {
            print("Missing isolated profile, bundle or verified CLI.")
            exit(1)
        }
        for personal in [false, true] {
            let status = LocalPlugin.install(personal: personal)
            guard status == .success else {
                print(status.rawValue)
                exit(1)
            }
        }
        print("Both plugins verified in an isolated HOME. Executables, manifests and skills match.")
    }
}
