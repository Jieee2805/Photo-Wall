import Foundation
import CoreText

/// Handles macOS-standard project persistence, Security-Scoped Bookmarks, and CoreText font enumeration.
public struct ProjectStoreService: Sendable {
    public let projectsDirectoryURL: URL

    public init(projectsDirectoryURL: URL? = nil) {
        if let custom = projectsDirectoryURL {
            self.projectsDirectoryURL = custom
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            self.projectsDirectoryURL = appSupport
                .appendingPathComponent("YOHAKU", isDirectory: true)
                .appendingPathComponent("Projects", isDirectory: true)
        }
    }

    private func ensureDir() throws {
        try FileManager.default.createDirectory(at: projectsDirectoryURL, withIntermediateDirectories: true)
    }

    @discardableResult
    public func saveProject(name: String, docJSON: String) throws -> URL {
        try ensureDir()
        var dict = try JSONHelpers.parseDictionary(docJSON)
        dict["name"] = name
        let safe = Self.safeProjectSlug(name)
        let url = projectsDirectoryURL.appendingPathComponent("\(safe).yohaku.json")
        let data = try JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: .atomic)
        return url
    }

    public func listProjects() -> [SavedProjectSummary] {
        try? ensureDir()
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: projectsDirectoryURL,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var list: [SavedProjectSummary] = []
        for url in urls where url.lastPathComponent.hasSuffix(".yohaku.json") {
            guard let data = try? Data(contentsOf: url),
                  let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            let fallbackName = url.lastPathComponent.replacingOccurrences(of: ".yohaku.json", with: "")
            list.append(SavedProjectSummary(
                name: (dict["name"] as? String) ?? fallbackName,
                fileName: url.lastPathComponent,
                fileURL: url,
                updatedAt: mod,
                styleId: (dict["styleId"] as? String) ?? "photowall",
                folderPath: (dict["folderPath"] as? String) ?? ""
            ))
        }
        return list.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func loadProject(from url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        guard let str = String(data: data, encoding: .utf8) else {
            throw CoreBridgeError.invalidJSON("无法按 UTF-8 读取工程文件")
        }
        _ = try JSONHelpers.parseDictionary(str)
        return str
    }

    public func deleteProject(fileName: String) throws {
        let safe = URL(fileURLWithPath: fileName).lastPathComponent
        guard safe.hasSuffix(".yohaku.json") else {
            throw CoreBridgeError.invalidJSON("无效的工程文件名")
        }
        let target = projectsDirectoryURL.appendingPathComponent(safe)
        try FileManager.default.removeItem(at: target)
    }

    // MARK: - Security-Scoped Bookmarks (Sandbox-friendly persistent folder access)

    public static func saveBookmark(for folderURL: URL, key: String = "lastPhotoFolderBookmark") {
        if let data = try? folderURL.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    public static func restoreBookmark(key: String = "lastPhotoFolderBookmark") -> URL? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else { return nil }
        if isStale {
            saveBookmark(for: url, key: key)
        }
        return url
    }

    // MARK: - Dynamic CoreText Font Catalog

    public static func availableSystemFontFamilies() -> [String] {
        guard let cfArray = CTFontManagerCopyAvailableFontFamilyNames() as? [String] else {
            return []
        }
        return cfArray.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private static func safeProjectSlug(_ raw: String) -> String {
        let chars = raw.unicodeScalars.map { s -> String in
            let v = s.value
            let ok = (v >= 0x30 && v <= 0x39) || (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A)
                || (v >= 0x4E00 && v <= 0x9FA5) || v == 0x5F || v == 0x2D
            return ok ? String(s) : "_"
        }.joined()
        let out = String(chars.prefix(64))
        return out.isEmpty ? "yohaku_project" : out
    }
}
