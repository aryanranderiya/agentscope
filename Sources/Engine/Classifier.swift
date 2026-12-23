import Foundation
import SamplerCore

/// What a process is, in words and as an icon, from its name, path and arguments.
struct Classification {
    var label: String
    var role: String?
    var icon: String
    var agentTool: String?
}

enum Classifier {
    /// Agent CLIs; the key is the tool id, the value its Rex icon.
    static let agentTools: [String: String] = [
        "claude": "claude-code", "codex": "codex", "opencode": "opencode", "cursor-agent": "cursor",
        "gemini": "gemini", "amp": "amp", "droid": "droid", "goose": "goose", "crush": "crush",
        "kiro": "kiro", "copilot": "copilot", "junie": "junie", "kimi": "kimi",
    ]

    static let toolNames: [String: String] = [
        "claude": "Claude Code", "codex": "Codex", "opencode": "OpenCode", "cursor-agent": "Cursor Agent",
        "gemini": "Gemini CLI", "amp": "Amp", "droid": "Droid", "goose": "Goose", "crush": "Crush",
        "kiro": "Kiro", "copilot": "Copilot", "junie": "Junie", "kimi": "Kimi",
    ]

    /// Executable or script name to its Rex icon (ui/public/icons/rex/<id>.svg).
    static let rexIcons: [String: String] = [
        "node": "node", "npm": "node", "npx": "node", "tsx": "node", "ts-node": "node", "nx": "node",
        "bun": "bun", "bunx": "bun", "pnpm": "pnpm", "yarn": "yarn", "vite": "vite", "vitest": "vite",
        "turbo": "turborepo", "python": "python", "python3": "python", "pytest": "python", "uv": "uv", "uvx": "uv",
        "mise": "mise", "git": "git", "gh": "github", "docker": "docker", "dockerd": "docker",
        "com.docker.backend": "docker", "orbstack": "orbstack", "OrbStack Helper": "orbstack",
        "postgres": "postgres", "psql": "postgres", "redis": "redis", "redis-server": "redis", "redis-cli": "redis",
        "sqlite3": "sqlite", "ollama": "ollama", "tailscale": "tailscale", "tailscaled": "tailscale",
        "caddy": "caddy", "zsh": "shell", "-zsh": "shell", "bash": "shell", "-bash": "shell", "sh": "shell",
        "fish": "shell", "nu": "shell", "bfs": "shell", "ugrep": "shell", "nvim": "neovim", "vim": "vim", "emacs": "emacs", "nano": "nano",
        "hx": "helix", "htop": "htop", "btop": "btop", "top": "shell-top", "rustc": "rust", "cargo": "rust",
        "rust-analyzer": "rust", "go": "go", "gopls": "go", "swift": "swift", "swift-frontend": "swift",
        "sourcekit-lsp": "swift", "swift-build": "swift", "xcodebuild": "xcode", "clang": "clang",
        "cmake": "cmake", "ruby": "ruby", "php": "php", "zig": "zig", "terraform": "terraform",
        "kubectl": "kubernetes", "k9s": "k9s", "rclone": "rclone", "stripe": "stripe", "vercel": "vercel",
        "wrangler": "cloudflare", "workerd": "cloudflare", "cloudflared": "cloudflare",
        "caffeinate": "shell-caffeinate", "sleep": "shell-sleep", "curl": "shell-curl", "man": "shell-manual",
        "tail": "shell-log", "rex": "rex", "tart": "tart", "podman": "podman", "nix": "nix", "brew": "homebrew",
        "tilt": "tilt", "duckdb": "duckdb", "jupyter": "jupyter", "julia": "julia", "dotnet": "net",
        "gradle": "gradle", "kotlin": "kotlin", "dart": "dart", "flutter": "flutter", "typst": "typst",
        "yazi": "yazi", "jj": "jj", "pulumi": "pulumi", "modal": "modal", "e2b": "e2b", "fzf": "fzf",
        "llama-server": "llama", "llama-cli": "llama", "delta": "delta", "bat": "bat", "planetscale": "planetscale",
        "pscale": "planetscale", "netlify": "netlify", "railway": "railway", "heroku": "heroku", "vault": "vault",
        "consul": "consul", "nomad": "nomad", "packer": "packer", "vagrant": "vagrant", "bazel": "bazel",
        "buck2": "buck", "sublime_text": "sublime", "micro": "micro", "kak": "kakoune", "deno": "node",
    ]

    /// A container's tile, from the last part of its image name.
    static func icon(image: String) -> String {
        let name = image.split(separator: "/").last?.split(whereSeparator: { ":@".contains($0) }).first.map(String.init) ?? image
        let known = [name] + name.split(separator: "-").map(String.init)
        return "r:\(known.lazy.compactMap { rexIcons[$0] }.first ?? "docker")"
    }

    static let interpreters: Set<String> = ["node", "bun", "deno", "python", "python3", "ruby", "uv", "uvx"]

    static func classify(_ process: RawProcess) -> Classification {
        let name = baseName(process)
        let script = scriptName(process, executable: name)
        let tool = agentTool(executable: name, script: script, args: process.args)
        let isEmbedded = process.path.map { ($0 as NSString).lastPathComponent != name } ?? false
        let appBundle = isEmbedded ? nil : process.path.flatMap(outermostAppBundle)
        let rex = tool.flatMap { agentTools[$0] } ?? script.flatMap { rexIcons[$0] } ?? rexIcons[name]
            ?? rexIcons[normalizedInterpreter(name)]
        let icon: String
        if let tool, let tile = agentTools[tool] {
            icon = "r:\(tile)"
        } else if let appBundle {
            icon = "a:\(appBundle)"
        } else if let rex {
            icon = "r:\(rex)"
        } else {
            icon = "x"
        }
        let role = describeRole(process, executable: name, script: script)
        return Classification(label: name, role: role, icon: icon, agentTool: tool)
    }

    static func baseName(_ process: RawProcess) -> String {
        guard let path = process.path else { return process.name }
        let executable = (path as NSString).lastPathComponent
        return embeddedTool(process, in: executable) ?? executable
    }

    /// An agent CLI runs its bundled search tools as itself under another argv[0] (claude as "bfs" or "ugrep"); that is a command, not a second agent.
    private static func embeddedTool(_ process: RawProcess, in executable: String) -> String? {
        guard agentTools[executable] != nil, let first = process.args.first else { return nil }
        let invokedAs = (first as NSString).lastPathComponent
        return invokedAs.isEmpty || invokedAs == executable ? nil : invokedAs
    }

    static func normalizedInterpreter(_ name: String) -> String {
        if name.hasPrefix("python") || name == "Python" { return "python" }
        return name
    }

    static func outermostAppBundle(_ path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        return String(path[..<range.lowerBound]) + ".app"
    }

    /// The script or module an interpreter is running, named by its package where possible.
    static func scriptName(_ process: RawProcess, executable: String) -> String? {
        let interpreter = normalizedInterpreter(executable)
        guard interpreters.contains(interpreter) else { return nil }
        let args = Array(process.args.dropFirst())
        var index = 0
        while index < args.count {
            let arg = args[index]
            if interpreter == "python", arg == "-m", index + 1 < args.count { return args[index + 1].components(separatedBy: ".").first }
            if (interpreter == "uv" || interpreter == "uvx"), arg == "run" || arg == "tool" { index += 1; continue }
            if arg == "-c" || arg == "-e" || arg == "--eval" { return nil }
            if interpreter == "python", arg == "-X" || arg == "-W" { index += 2; continue }
            if arg.hasPrefix("-") { index += 1; continue }
            return packageName(fromScript: arg)
        }
        return nil
    }

    /// File names that say nothing without their folder.
    private static let genericScripts: Set<String> = ["run", "main", "__main__", "index", "cli", "server", "app", "start"]

    static func packageName(fromScript path: String) -> String {
        // Resolves "node_modules/.bin/../jscpd/bin/jscpd" to the package it really runs.
        let parts = (path as NSString).standardizingPath.split(separator: "/").map(String.init)
        if let binIndex = parts.lastIndex(of: ".bin"), binIndex + 1 < parts.count { return parts[binIndex + 1] }
        if let moduleIndex = parts.lastIndex(of: "node_modules"), moduleIndex + 1 < parts.count {
            let first = parts[moduleIndex + 1]
            if first.hasPrefix("@"), moduleIndex + 2 < parts.count { return "\(first)/\(parts[moduleIndex + 2])" }
            return first
        }
        if let file = parts.last {
            let name = (file as NSString).deletingPathExtension
            return genericScripts.contains(name) && parts.count > 1 ? "\(parts[parts.count - 2])/\(name)" : name
        }
        return path
    }

    static func agentTool(executable: String, script: String?, args: [String]) -> String? {
        if agentTools[executable] != nil { return executable }
        if let script {
            switch script {
            case "@anthropic-ai/claude-code": return "claude"
            case "@openai/codex": return "codex"
            case "@google/gemini-cli": return "gemini"
            case "opencode-ai": return "opencode"
            default: return agentTools[script] != nil ? script : nil
            }
        }
        return nil
    }

    /// A few words on what the process is doing, when the arguments say more than the name.
    static func describeRole(_ process: RawProcess, executable: String, script: String?) -> String? {
        let args = process.args
        let joined = args.joined(separator: " ")
        if joined.contains("execnet") || joined.contains("exec(eval(sys.stdin.readline()))") { return "pytest worker" }
        if script == "pytest" || args.contains(where: { $0.hasSuffix("/pytest") }) {
            if let n = args.firstIndex(of: "-n"), n + 1 < args.count { return "pytest · \(args[n + 1]) workers" }
            return "pytest"
        }
        if joined.contains("typescript/lib/tsserver") || script == "tsserver" { return "TypeScript server" }
        if script == "typescript", joined.contains("tsc") { return "tsc" }
        if joined.contains("mutmut") { return "mutation testing" }
        if let script, script.lowercased().contains("mcp") { return "MCP · \(script)" }
        if joined.contains(" mcp ") || joined.hasSuffix(" mcp") || joined.contains("mcp-server") || joined.contains("server-mcp") {
            return "MCP server"
        }
        if let script, normalizedInterpreter(executable) != script, script.contains(where: \.isLetter) { return script }
        return nil
    }
}
