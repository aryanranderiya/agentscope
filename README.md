# AgentScope

A Mac process monitor that shows which AI agent, and which chat, started each process.

Activity Monitor tells you that `node` is using 4 GB. AgentScope tells you it is the dev server your "Mobile app redesign" chat started.

## What it shows

- **Processes:** every process in one list, heaviest first, with the agent or app and the chat that started it.
- **By owner:** the same processes grouped by chat and app.
- **Where it goes:** everything sorted by purpose (chats, MCP servers, browsers, containers, macOS), adding up to the whole Mac.
- **Quiet chats:** chats that have done nothing for 30 minutes, and what closing them would free.
- **Leftovers:** work a finished chat left running. A container that still has network traffic is not counted.
- **Warnings:** the menu bar icon turns orange, and you get a notification, when the Mac spends its time compressing and uncompressing memory.

Right-click any line to quit it, stop a container, open its chat or show its folder.

It recognises Claude Code, Codex, OpenCode, Cursor Agent, Gemini CLI, Amp, Droid, Goose, Crush, Kiro, Copilot, Junie and Kimi. Chat titles and quiet times come from [Conductor](https://conductor.build); agents in a plain terminal are named by their folder. Containers are read from OrbStack.

## Install

You need macOS 15 or later and Xcode.

```sh
swift build -c release --product agentscope-sampler
sudo scripts/install-sampler.sh "$PWD/.build/release/agentscope-sampler" "$(id -u)"

AGENTSCOPE_SIGN_IDENTITY=- scripts/build-app.sh
open build/AgentScope.app
```

`AGENTSCOPE_SIGN_IDENTITY=-` signs the app for this Mac only. Leave it out if you have a Developer ID certificate.

The first two lines install a small helper that runs as root, because macOS only lets root read other users' processes. It only reads, and it only answers your user account. To remove it:

```sh
sudo launchctl bootout system/io.agentscope.sampler
sudo rm /Library/LaunchDaemons/io.agentscope.sampler.plist /Library/PrivilegedHelperTools/io.agentscope.sampler
```

## How it works

| Part | Job |
|---|---|
| `agentscope-sampler` | The root helper. Reads every process's counters. |
| `Engine` | Works out rates, names each process and finds who started it. |
| `ProcessList` | Sorts, filters and groups. No interface code, so it is easy to test. |
| `AgentScopeApp` | The window and menu bar icon. |

A process belongs to an agent if the agent is its ancestor, or if the agent's session id is in its environment, which still works after it detaches.

The list is drawn on the CPU into two shared surfaces. Drawing on the GPU added about 75 MB of driver memory in our tests.

## Develop

```sh
swift test
build/AgentScope.app/Contents/MacOS/AgentScope --picture out.png breakdown memory   # save the window as a picture
open -n -W build/AgentScope.app --args --redraws "$PWD/redraws.txt"                 # which windows keep redrawing the screen
```

## Licence

The code is [MIT](LICENSE). The process icons in `Resources/icons` come from the Rex app and are not covered by that licence. Product names and logos belong to their owners.
