import Foundation

/// Repository root and checked-out branch for a folder, cached briefly.
final class GitInfo {
    struct Repo {
        var root: String
        var branch: String?
    }

    private var cache: [String: (Repo?, Date)] = [:]
    private static let ttl: TimeInterval = 10

    func repo(containing folder: String) -> Repo? {
        if let (repo, at) = cache[folder], Date().timeIntervalSince(at) < Self.ttl { return repo }
        let repo = find(folder)
        cache[folder] = (repo, Date())
        return repo
    }

    private func find(_ folder: String) -> Repo? {
        let fm = FileManager.default
        var current = (folder as NSString).standardizingPath
        while current != "/" && !current.isEmpty {
            let dotGit = current + "/.git"
            var isDirectory: ObjCBool = false
            if fm.fileExists(atPath: dotGit, isDirectory: &isDirectory) {
                let gitDir = isDirectory.boolValue ? dotGit : linkedGitDir(dotGit, base: current)
                return Repo(root: current, branch: gitDir.flatMap(branch))
            }
            current = (current as NSString).deletingLastPathComponent
        }
        return nil
    }

    private func linkedGitDir(_ file: String, base: String) -> String? {
        guard let text = try? String(contentsOfFile: file, encoding: .utf8), text.hasPrefix("gitdir:") else { return nil }
        let path = text.dropFirst("gitdir:".count).trimmingCharacters(in: .whitespacesAndNewlines)
        return path.hasPrefix("/") ? path : (base as NSString).appendingPathComponent(path)
    }

    private func branch(_ gitDir: String) -> String? {
        guard let head = try? String(contentsOfFile: gitDir + "/HEAD", encoding: .utf8) else { return nil }
        let trimmed = head.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("ref: refs/heads/") { return String(trimmed.dropFirst("ref: refs/heads/".count)) }
        return "detached \(trimmed.prefix(7))"
    }
}
