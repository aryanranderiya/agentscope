# AgentScope

A Mac process monitor that shows which AI agent, and which chat, started each process.

![Every process, with the agent and chat that started it](docs/processes.png)

Activity Monitor tells you that `node` is using 4 GB. AgentScope tells you it is the dev server your "Mobile app redesign" chat started.

## What it shows

### Every process, and who started it

The heaviest process comes first, with its agent or app, its chat and the last five minutes. Click a row to see its folder, its full command and everything that led to it. Click a chat to see only what that chat is running.

### Each chat, and what it is running

![Processes grouped by chat](docs/owners.png)

Open a chat to see the commands it is running and the helpers it keeps open, such as MCP servers. A moon marks a chat that has done nothing for 30 minutes.

### Where the memory and CPU go

![Everything by purpose, adding up to the whole Mac](docs/breakdown.png)

Every process is sorted by what it is for, so the figures add up to the whole Mac. Orange marks what you can probably close: quiet chats, and work a finished chat left running. A container that still has network traffic is not counted as left behind.

### Warnings in the menu bar

The menu bar icon turns orange, and you get a notification, when your Mac has spent a minute compressing and uncompressing memory instead of doing your work. Its menu lists the quiet chats and the heaviest ones. It keeps watching when you close the window.

### Quit, stop, open

Right-click any line to quit it, stop a container, open its chat or show its folder. AgentScope follows your Mac's light or dark appearance.

![The light appearance, showing only what agents are running](docs/light.png)

The screenshots show made-up data.

### What it recognises

Claude Code, Codex, OpenCode, Cursor Agent, Gemini CLI, Amp, Droid, Goose, Crush, Kiro, Copilot, Junie and Kimi. Chat titles and quiet times come from [Conductor](https://conductor.build); agents in a plain terminal are named by their folder. Containers are read from OrbStack.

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
open -n -W build/AgentScope.app --args --picture "$PWD/out.png" breakdown memory demo   # save the window as a picture, with made-up data
open -n -W build/AgentScope.app --args --redraws "$PWD/redraws.txt"                 # which windows keep redrawing the screen
```

## Licence

The code is [MIT](LICENSE). The process icons in `Resources/icons` come from the Rex app and are not covered by that licence. Product names and logos belong to their owners.
