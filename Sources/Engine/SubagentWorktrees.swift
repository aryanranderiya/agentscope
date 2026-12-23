import Darwin
import Foundation

/// Finds the chat behind a subagent's worktree: Claude names the folder "agent-<id>" and keeps that subagent's transcript under its chat's id.
final class SubagentWorktrees {
    private var sessions: [String: String?] = [:]

    func sessionId(forPath path: String) -> String? {
        guard let folder = path.split(separator: "/").first(where: isSubagent).map(String.init) else { return nil }
        if let known = sessions[folder] { return known }
        let found = search(folder)
        sessions[folder] = .some(found)
        return found
    }

    private func isSubagent(_ component: Substring) -> Bool {
        component.hasPrefix("agent-") && component.count > 12 && component.dropFirst(6).allSatisfy(\.isHexDigit)
    }

    private func search(_ folder: String) -> String? {
        var matches = glob_t()
        defer { globfree(&matches) }
        guard glob("\(NSHomeDirectory())/.claude/projects/*/*/subagents/\(folder).jsonl", 0, nil, &matches) == 0,
              let first = matches.gl_pathv[0] else { return nil }
        let parts = String(cString: first).split(separator: "/")
        return parts.count > 3 ? String(parts[parts.count - 3]) : nil
    }
}
