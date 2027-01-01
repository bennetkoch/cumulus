import Foundation
import KonturCore

/// A development fixture. It accepts MCP over stdin and nothing else.
@main enum SampleMCP {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args == ["--agent-demo"] {
            let share = AgentShare()
            do { try share.allowDashboardExample() } catch { exit(65) }
            Transport(share, dashboards: true).serve()
            return
        }
        guard args == ["--mcp"] else { exit(64) }
        let share = AgentShare()
        share.allow(Rollup(.agentExample), goal: Goal())
        Transport(share).serve()
    }
}
