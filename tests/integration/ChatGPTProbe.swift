// Compile this file together with TunnelPlan.swift only for the loopback test.
// No runtime keys, user preferences, platform requests or bank connections.
import Foundation

@main enum ChatGPTProbe {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 6, let port = UInt16(args[3]), port >= 1024,
              args[2].hasSuffix("/Kontur") else { exit(64) }
        let root = URL(fileURLWithPath: args[4], isDirectory: true)
        let fixture = "offline-fixture-not-a-runtime-credential"
        let worker = try TunnelPlan.prepared(
            helper: URL(fileURLWithPath: args[1]), id: args[5], credential: fixture, personal: false,
            directory: root, executable: URL(fileURLWithPath: args[2]), stopped: {})
        guard var launch = worker.arguments, let index = launch.firstIndex(of: "--control-plane.base-url"),
              launch[index + 1] == "https://api.openai.com", launch.contains("command=./Kontur --agent-demo,channel=main"),
              !launch.joined().contains(fixture), !(worker.environment ?? [:]).values.contains(fixture) else { exit(64) }
        launch[index + 1] = "http://127.0.0.1:\(port)"
        worker.arguments = launch
        try worker.run()
        if !worker.isRunning { exit(67) }
        guard readLine() == "stop" else {
            if worker.isRunning { worker.terminate() }
            exit(65)
        }
        if worker.isRunning { worker.terminate() }
        worker.waitUntilExit()
        guard worker.terminationReason == .uncaughtSignal || worker.terminationStatus == 0 else { exit(66) }
    }
}
