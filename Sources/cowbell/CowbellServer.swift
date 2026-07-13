// cowbell — the MCP server (stdio transport).
//
// Exposes two tools:
//   • ring_cowbell  — ring the bell with a message when a task is done.
//   • test_cowbell  — ring a quick test bell (handy for setup checks).
//
// Both post a `DistributedNotificationCenter` notification that the
// `Cowbell.app` menu bar app observes. The server itself is stateless and
// tiny — it just translates MCP tool calls into bell rings.
//
// Add it to ~/.hermes/config.yaml:
//
//   mcp_servers:
//     cowbell:
//       command: "/path/to/Cowbell/.build/release/cowbell"
//
// Then agents can call `mcp_cowbell_ring_cowbell` when they finish a job.

import Foundation
import MCP
import CowbellCore

@main
struct CowbellServer {
    static func main() async throws {
        let server = Server(
            name: "cowbell",
            version: "0.1.0",
            capabilities: .init(
                tools: .init(listChanged: false)
            )
        )

        // -- Tool list -----------------------------------------------------
        await server.withMethodHandler(ListTools.self) { _ in
            let tools = [
                Tool(
                    name: "ring_cowbell",
                    description: """
                        Ring the cowbell to let the human know an agent has \
                        finished a long-horizon task. Plays a sound and shows \
                        a notification on the user's Mac. Use this when a \
                        long-running job is complete and the human should be \
                        alerted. Requires the Cowbell menu bar app to be \
                        running for the sound/notification to appear.
                        """,
                    inputSchema: .object([
                        "type": .string("object"),
                        "properties": .object([
                            "message": .object([
                                "type": .string("string"),
                                "description": .string(
                                    "What the agent finished, e.g. 'Deployed staging build and all tests pass.'"
                                ),
                            ]),
                            "title": .object([
                                "type": .string("string"),
                                "description": .string(
                                    "Optional short title for the notification. Defaults to 'Task Complete'."
                                ),
                            ]),
                            "level": .object([
                                "type": .string("string"),
                                "enum": .array([
                                    .string("info"),
                                    .string("success"),
                                    .string("warning"),
                                    .string("error"),
                                ]),
                                "description": .string(
                                    "Severity / flavour. Defaults to 'success'."
                                ),
                                "default": .string("success"),
                            ]),
                            "agent_name": .object([
                                "type": .string("string"),
                                "description": .string(
                                    "Optional name of the agent ringing the bell, e.g. 'hermes' or 'codex'."
                                ),
                            ]),
                        ]),
                        "required": .array([.string("message")]),
                    ])
                ),
                Tool(
                    name: "test_cowbell",
                    description: """
                        Ring a quick test cowbell. Use this to verify that the \
                        Cowbell menu bar app is running and wired up correctly. \
                        No parameters needed.
                        """,
                    inputSchema: .object([
                        "type": .string("object"),
                        "properties": .object([:])
                    ])
                ),
            ]
            return .init(tools: tools)
        }

        // -- Tool calls ----------------------------------------------------
        await server.withMethodHandler(CallTool.self) { params in
            switch params.name {
            case "ring_cowbell":
                let message = params.arguments?["message"]?.stringValue ?? ""
                if message.isEmpty {
                    return .init(
                        content: [.text(text: "The 'message' parameter is required for ring_cowbell.", annotations: nil, _meta: nil)],
                        isError: true
                    )
                }
                let title = params.arguments?["title"]?.stringValue ?? "Task Complete"
                let levelRaw = params.arguments?["level"]?.stringValue ?? "success"
                let level = RingLevel(rawValue: levelRaw) ?? .success
                let agentName = params.arguments?["agent_name"]?.stringValue

                let event = RingEvent(
                    message: message,
                    title: title,
                    level: level,
                    agentName: agentName
                )
                event.post()

                let who = agentName.map { " from \($0)" } ?? ""
                return .init(
                    content: [.text(text: "🔔 Cowbell rung\(who)! The human has been notified: \"\(message)\"", annotations: nil, _meta: nil)],
                    isError: false
                )

            case "test_cowbell":
                let event = RingEvent(
                    message: "This is a test ring. If you heard a cowbell, Cowbell is working!",
                    title: "Cowbell Test",
                    level: .info,
                    agentName: "cowbell-self-test"
                )
                event.post()
                return .init(
                    content: [.text(text: "🔔 Test cowbell rung. If the Cowbell app is running, you should have heard it and seen a notification.", annotations: nil, _meta: nil)],
                    isError: false
                )

            default:
                return .init(
                    content: [.text(text: "Unknown tool: \(params.name)", annotations: nil, _meta: nil)],
                    isError: true
                )
            }
        }

        // -- Start ---------------------------------------------------------
        let transport = StdioTransport()
        try await server.start(transport: transport)

        // `start()` spawns the message loop in a background Task and returns
        // immediately, so we must block here until that task finishes (i.e.
        // until stdin closes / the transport ends). Without this the process
        // would exit before any tool call is handled.
        await server.waitUntilCompleted()
    }
}