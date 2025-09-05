//
//  ResourceLoader.swift
//  Vector2FA
//
//  Centralized loader for packaged resources under `Sources/App/Resources/**`.
//  - Uses `Bundle.module` for SPM-bundled files.
//  - In DEBUG, falls back to reading directly from the source tree.
//  - Optional override root via env: VECTOR_RESOURCES_ROOT
//
//  Usage:
//
//    // Prefer the Vapor entry point (if Vapor is present):
//    let loader = app.resources
//    let html = try await loader.text(file: "otp.html", in: .emailTemplates)
//
//    // Or standalone:
//    let html = try await ResourceLoader.shared.text(file: "otp.html", in: .emailTemplates)
//
//    // Render with tokens:
//    let body = loader.render(template: html, values: ["CODE": "123456"], escapeHTML: true)
//
//    // Decode JSON config:
//    struct Limits: Decodable { let maxRequestsPerMinute: Int }
//    let cfg: Limits = try await loader.decodeJSON(Limits.self, file: "rate-limits.json", in: .config)
//

import Foundation

#if canImport(Vapor)
import Vapor
#endif

// MARK: - ResourceLoader

public actor ResourceLoader {
    // Singleton for non-Vapor contexts
    public static let shared = ResourceLoader()

    /// Well-known subdirectories under `Resources/`.
    public enum Dir: String, Sendable {
        case emailTemplates = "Email/Templates"
        case emailLayouts   = "Email/Layouts"
        case emailPartials  = "Email/Partials"
        case pushTemplates  = "Push/Templates"
        case i18n           = "i18n"
        case api            = "API"
        case apiExamples    = "API/examples"
        case config         = "Config"
        case pages          = "Pages"
        case seeds          = "Seeds"
        case policies       = "Policies"
        case emailsPreview  = "EmailsPreview"
    }

    public enum ResourceError: Swift.Error, CustomStringConvertible {
        case notFound(file: String, subpath: String?)
        case unreadable(url: URL, underlying: Swift.Error)
        case decodeFailed(file: String, reason: String)

        public var description: String {
            switch self {
            case let .notFound(file, sub):
                return "Resource not found: \(file)\(sub.map { " in \($0)" } ?? "")"
            case let .unreadable(url, err):
                return "Resource unreadable at \(url.path): \(err)"
            case let .decodeFailed(file, reason):
                return "Failed decoding resource '\(file)': \(reason)"
            }
        }
    }

    // MARK: Caches (by canonical key "subdir/file.ext")
    private var textCache: [String: String] = [:]
    private var dataCache: [String: Data] = [:]

    // MARK: Environment knob
    // If set, this absolute path is used before Bundle.module.
    // Example: export VECTOR_RESOURCES_ROOT=$PWD/Sources/App/Resources
    private let overrideRoot: URL? = {
        if let p = ProcessInfo.processInfo.environment["VECTOR_RESOURCES_ROOT"], !p.isEmpty {
            return URL(fileURLWithPath: p, isDirectory: true)
        }
        return nil
    }()

    public init() {}

    // MARK: Public API (Dir-typed)

    /// Load a UTF-8 text file from resources.
    public func text(file: String, in dir: Dir) async throws -> String {
        try await text(file: file, subpath: dir.rawValue)
    }

    /// Load raw data from resources.
    public func data(file: String, in dir: Dir) async throws -> Data {
        try await data(file: file, subpath: dir.rawValue)
    }

    /// Decode JSON into a Decodable model.
    public func decodeJSON<T: Decodable>(
        _ type: T.Type,
        file: String,
        in dir: Dir,
        decoder: JSONDecoder = JSONDecoder()
    ) async throws -> T {
        try await decodeJSON(type, file: file, subpath: dir.rawValue, decoder: decoder)
    }

    // MARK: Public API (String subpath overloads)

    /// Load a UTF-8 text file from a custom subpath under `Resources/`.
    public func text(file: String, subpath: String? = nil) async throws -> String {
        let key = canonicalKey(file: file, subpath: subpath)
        if let cached = textCache[key] { return cached }
        let url = try findURL(file: file, subpath: subpath)
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            textCache[key] = content
            return content
        } catch {
            throw ResourceError.unreadable(url: url, underlying: error)
        }
    }

    /// Load raw bytes from a custom subpath.
    public func data(file: String, subpath: String? = nil) async throws -> Data {
        let key = canonicalKey(file: file, subpath: subpath)
        if let cached = dataCache[key] { return cached }
        let url = try findURL(file: file, subpath: subpath)
        do {
            let bytes = try Data(contentsOf: url)
            dataCache[key] = bytes
            return bytes
        } catch {
            throw ResourceError.unreadable(url: url, underlying: error)
        }
    }

    /// Decode JSON using a custom subpath.
    public func decodeJSON<T: Decodable>(
        _ type: T.Type,
        file: String,
        subpath: String? = nil,
        decoder: JSONDecoder = JSONDecoder()
    ) async throws -> T {
        let bytes = try await data(file: file, subpath: subpath)
        do {
            return try decoder.decode(T.self, from: bytes)
        } catch {
            throw ResourceError.decodeFailed(
                file: canonicalKey(file: file, subpath: subpath),
                reason: "\(error)"
            )
        }
    }

    /// Ultra-light templating: replaces `{{token}}` with values.
    /// - Parameter escapeHTML: If true, HTML-escape replacement values (good for HTML emails).
    public func render(template: String, values: [String: String], escapeHTML: Bool = false) -> String {
        guard !values.isEmpty else { return template }
        var rendered = template
        for (k, rawVal) in values {
            let v = escapeHTML ? htmlEscape(rawVal) : rawVal
            rendered = rendered.replacingOccurrences(of: "{{\(k)}}", with: v)
        }
        return rendered
    }

    /// Preload a set of files into cache (e.g. at app boot).
    @discardableResult
    public func preload(_ items: [(file: String, dir: Dir)]) async -> [String] {
        var loaded: [String] = []
        for (file, dir) in items {
            let key = canonicalKey(file: file, subpath: dir.rawValue)
            if textCache[key] != nil || dataCache[key] != nil { continue }
            if let url = try? findURL(file: file, subpath: dir.rawValue),
               let content = try? String(contentsOf: url, encoding: .utf8) {
                textCache[key] = content
                loaded.append(key)
            }
        }
        return loaded
    }

    /// Clear caches (useful for live-reload in dev).
    public func invalidateCache() {
        textCache.removeAll(keepingCapacity: false)
        dataCache.removeAll(keepingCapacity: false)
    }

    // MARK: Internals

    private func canonicalKey(file: String, subpath: String?) -> String {
        if let sub = subpath, !sub.isEmpty { return "\(sub)/\(file)" }
        return file
    }

    private func splitNameAndExtension(_ file: String) -> (name: String, ext: String?) {
        let ns = file as NSString
        let ext = ns.pathExtension.isEmpty ? nil : ns.pathExtension
        let name = ext == nil ? file : ns.deletingPathExtension
        return (name, ext)
    }

    private func findURL(file: String, subpath: String?) throws -> URL {
        // 1) Explicit override root (highest precedence)
        if let root = overrideRoot {
            let u = url(atRoot: root, file: file, subpath: subpath)
            if exists(u) { return u }
        }

        // 2) Bundle.module (SPM resource)
        if let u = bundledURL(file: file, subpath: subpath) {
            return u
        }

        // 3) Dev-time fallback: walk the source tree
        if let u = debugFilesystemURL(file: file, subpath: subpath) {
            return u
        }

        throw ResourceError.notFound(file: file, subpath: subpath)
    }

    private func bundledURL(file: String, subpath: String?) -> URL? {
        let (name, ext) = splitNameAndExtension(file)
        return Bundle.module.url(forResource: name, withExtension: ext, subdirectory: subpath)
    }

    #if DEBUG
    /// Derives `Sources/App/Resources/<subpath>/<file>` from this file’s location:
    /// `Sources/App/Support/Resources/ResourceLoader.swift` → ascend to `Sources/App`, then append `Resources`.
    private func debugFilesystemURL(file: String, subpath: String?) -> URL? {
        let thisFile = URL(fileURLWithPath: #filePath)
        let appDir = thisFile
            .deletingLastPathComponent() // .../Support/Resources
            .deletingLastPathComponent() // .../Support
            .deletingLastPathComponent() // .../App
        let resourcesDir = appDir.appendingPathComponent("Resources", isDirectory: true)
        let u = url(atRoot: resourcesDir, file: file, subpath: subpath)
        return exists(u) ? u : nil
    }
    #else
    private func debugFilesystemURL(file: String, subpath: String?) -> URL? { nil }
    #endif

    private func url(atRoot root: URL, file: String, subpath: String?) -> URL {
        var u = root
        if let sub = subpath, !sub.isEmpty {
            for part in sub.split(separator: "/") {
                u.appendPathComponent(String(part), isDirectory: true)
            }
        }
        u.appendPathComponent(file, isDirectory: false)
        return u
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    private func htmlEscape(_ s: String) -> String {
        var out = s
        let map: [(String, String)] = [
            ("&", "&amp;"),
            ("<", "&lt;"),
            (">", "&gt;"),
            ("\"", "&quot;"),
            ("'", "&#39;")
        ]
        for (from, to) in map {
            out = out.replacingOccurrences(of: from, with: to)
        }
        return out
    }
}

// MARK: - Vapor integration (optional)

#if canImport(Vapor)
private struct ResourceLoaderKey: StorageKey { typealias Value = ResourceLoader }

public extension Application {
    /// App-scoped loader (lazy). Preferred entry point in a Vapor app.
    var resources: ResourceLoader {
        get {
            if let existing = storage[ResourceLoaderKey.self] { return existing }
            let created = ResourceLoader()
            storage[ResourceLoaderKey.self] = created
            return created
        }
        set { storage[ResourceLoaderKey.self] = newValue }
    }
}
#endif
