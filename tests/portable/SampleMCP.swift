import Foundation
import KonturCore

/// A development fixture. It accepts MCP over stdin and nothing else.
@main enum SampleMCP {
    static func main() {
        guard Array(CommandLine.arguments.dropFirst()) == ["--mcp"] else { exit(64) }
        let share = AgentShare()
        share.allow(Rollup(.agentExample), goal: Goal())
        Transport(share).serve()
    }
}
