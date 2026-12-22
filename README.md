# Cowbell

> *"I gotta have more cowbell!"* 

A tiny macOS menu bar app + MCP server that rings a cowbell when your AI agent finishes a long-horizon task. Instead of silently completing a 40-minute build-and-deploy and hoping you notice, the agent rings the cowbell — you hear a sound, see a notification, and get a dock bounce.

## How it works

Cowbell is two processes connected by `NSDistributedNotificationCenter`:

```
  AI agent  ──(MCP stdio)──▶  cowbell (MCP server)  ──(distributed notification)──▶  Cowbell.app (menu bar)
                                                                                         │
                                                                         plays sound + notification
                                                                         + dock bounce + history menu
```

1. **`Cowbell.app`** — a SwiftUI `MenuBarExtra` app that lives in your menu bar. It listens for the distributed notification `com.cowbell.ring` and, on receipt, plays a cowbell sound, shows a macOS notification, bounces the Dock icon, and records the ring in a history list.
2. **`cowbell`** — a lightweight MCP server (stdio transport) that exposes `ring_cowbell` and `test_cowbell` tools. When an agent calls a tool, the server posts the distributed notification. It knows nothing about sound or UI — it just rings the bell.
3. **`CowbellCore`** — a shared Swift library with the notification-name constants and the `RingEvent` payload model.

The two-process design means the app stays running (and holding your menu bar slot) while the MCP server is spawned fresh by each agent session. They never need to coordinate lifecycles.

## Requirements

- macOS 14.0+ (Sonoma / Sequoia / Tahoe — anything with `MenuBarExtra`)
- Swift 6.0+ / Xcode 16+ (Command Line Tools suffice; no full Xcode needed)

## Build & run

```bash
git clone https://github.com/pkidwell22/Cowbell.git
cd Cowbell
./script/build_and_run.sh          # debug build + launch the menu bar app
# or:
./script/build_and_run.sh release  # release build + launch
./script/build_and_run.sh --verify # build, launch, and verify the process is alive
```

This builds both targets with SwiftPM, stages a proper `Cowbell.app` bundle in `dist/` (with `LSUIElement=true` so it's menu-bar-only — no Dock icon), copies in the cowbell sound and Info.plist, and launches it. You should see a bell icon in your menu bar.

### The cowbell sound

The sound is synthesised by a small pure-stdlib Python script — no audio assets to license:

```bash
python3 script/generate_cowbell.py   # writes Resources/cowbell.wav
```

It's already committed at `Resources/cowbell.wav`, but you can regenerate it any time.

## Connect it to your agent

### Hermes Agent

Add the `cowbell` MCP server to `~/.hermes/config.yaml`:

```yaml
mcp_servers:
  cowbell:
    command: "/Users/you/Developer/Cowbell/.build/release/cowbell"
```

Then restart Hermes (`/reset` or relaunch). The tools appear as `mcp_cowbell_ring_cowbell` and `mcp_cowbell_test_cowbell`. Now when an agent finishes a long task it can ring your bell:

```
Agent: "I've finished deploying the staging build and all tests pass."
       → calls ring_cowbell(message: "Staging deployed, all tests pass", agent_name: "hermes")
       → ding! you hear the cowbell and see the notification
```

### Any MCP-compatible client

Cowbell speaks the standard MCP stdio protocol, so it works with Claude Desktop, Cursor, Continue, or any client that can launch stdio MCP servers. Point your client at the `cowbell` binary.

## Tools

### `ring_cowbell`

Ring the cowbell to alert the human that a task is done.

| Parameter    | Type   | Required | Default         | Description |
|--------------|--------|----------|-----------------|-------------|
| `message`    | string | **yes**  | —               | What the agent finished, e.g. `"Deployed staging build and all tests pass."` |
| `title`      | string | no       | `"Task Complete"` | Short title for the notification |
| `level`      | string | no       | `"success"`     | One of `info` / `success` / `warning` / `error` |
| `agent_name` | string | no       | —               | Name of the agent ringing, e.g. `"hermes"` |

### `test_cowbell`

Ring a quick test bell — no parameters. Use it to verify the app is running and wired up.

## The menu bar app

Click the bell icon in your menu bar to see:

- **Status line** — "Listening for rings…" or when it last rang.
- **Test button** — ring a test bell right now.
- **Recent rings** — the last 8 rings with timestamp, title, message, and agent name.
- **Clear** / **Quit** buttons.

The app requests notification permission on first launch so it can post macOS notifications alongside the sound.

## Project structure

```
Cowbell/
├── Package.swift                  # SwiftPM: CowbellCore + cowbell + CowbellApp
├── Sources/
│   ├── CowbellCore/
│   │   └── CowbellCore.swift      # notification name, RingEvent payload, poster
│   ├── cowbell/
│   │   └── CowbellServer.swift    # MCP server (stdio): ring_cowbell, test_cowbell
│   └── CowbellApp/
│       └── CowbellApp.swift       # MenuBarExtra app: sound, notifications, history
├── Resources/
│   ├── Info.plist                 # LSUIElement=true, bundle metadata
│   └── cowbell.wav                # synthesised cowbell sound
├── script/
│   ├── build_and_run.sh           # build + stage .app bundle + launch + verify
│   └── generate_cowbell.py        # regenerate the cowbell.wav sound asset
└── README.md
```

## Running from the build directory (no .app bundle)

If you just want to run the app from `.build/debug` without staging a bundle (useful during development), the app will still find the sound file by walking up from the executable to the repo's `Resources/` directory.

## License

MIT + NO CLAUDE License (MITNC-1.0) — see `LICENSE.md`. 
