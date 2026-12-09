import AppKit

/// Update check and messages, the way the other parametricsolutions apps do it (Abnicken docs/APP-SERVER.md):
/// one static file on the own webspace, `status.json` (format in server/README.md).
///
/// - Off until the person says yes once (asked in the welcome window, never as a popup).
/// - Then at most once a day one GET, without cookies or any ID; only "ToolpathPreview/<version>" goes along.
/// - Nothing is installed by itself: a new version is a line with a download button.
/// - Formats from the server land in "Server Formats"; they never take over an ending the app or the user
///   already reads (CustomFormat.serverFolder).
/// - Only the app talks to the network. The Quick Look extensions have no network entitlement.
/// - No answer, a broken file, no network: the app works as before, no retry loop.
final class Updates {
    static let shared = Updates()

    static var statusURL: URL {
        if let s = ProcessInfo.processInfo.environment["TOOLPATH_STATUS_URL"], let u = URL(string: s) { return u }
        return URL(string: "https://parametricsolutions.de/apps/toolpath-preview/status.json")!
    }

    static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    struct Status: Decodable {
        var version: String?
        var downloadURL: String?
        var notes: String?
        var notesDE: String?
        var messages: [Message]?
        var formats: [ServerFormat]?
    }

    struct Message: Decodable {
        var id: String
        var title: String?
        var titleDE: String?
        var text: String?
        var textDE: String?
        var url: String?
        var linkTitle: String?
        var linkTitleDE: String?
        var minVersion: String?
        var maxVersion: String?
        var from: String?
        var until: String?
    }

    /// A format description as it would lie in the formats folder, plus the file name to keep it under.
    struct ServerFormat: Decodable {
        var file: String
        var format: JSONValue
    }

    private let d = UserDefaults.standard
    private var running = false

    /// nil = not asked yet
    var enabled: Bool? {
        get { d.object(forKey: "updatesEnabled") as? Bool }
        set { d.set(newValue, forKey: "updatesEnabled") }
    }

    private var cacheFile: URL { CustomFormat.support.appendingPathComponent("status.json") }

    /// The last status that came in (kept on disk, so messages are there without asking again).
    var status: Status? {
        guard let data = try? Data(contentsOf: cacheFile) else { return nil }
        return try? JSONDecoder().decode(Status.self, from: data)
    }

    /// The newer version, if there is one.
    var update: (version: String, url: URL?, notes: String?)? {
        guard enabled == true, let s = status, let v = s.version, Self.compare(v, Self.appVersion) > 0 else { return nil }
        return (v, s.downloadURL.flatMap(URL.init(string:)), Lang.t(s.notes ?? "", s.notesDE ?? s.notes ?? "").nilIfEmpty)
    }

    /// Messages for this version and today, without the ones clicked away.
    var messages: [Message] {
        guard enabled == true, let list = status?.messages else { return [] }
        let gone = Set(d.stringArray(forKey: "updatesDismissed") ?? [])
        let today = Self.today()
        return list.filter { m in
            !gone.contains(m.id)
                && (m.minVersion.map { Self.compare(Self.appVersion, $0) >= 0 } ?? true)
                && (m.maxVersion.map { Self.compare(Self.appVersion, $0) <= 0 } ?? true)
                && (m.from.map { today >= $0 } ?? true)
                && (m.until.map { today <= $0 } ?? true)
        }
    }

    func dismiss(_ id: String) {
        var gone = d.stringArray(forKey: "updatesDismissed") ?? []
        if !gone.contains(id) { gone.append(id) }
        d.set(gone, forKey: "updatesDismissed")
    }

    /// At start: asks the server if the person said yes and the last answer is older than a day.
    func checkIfDue(_ done: @escaping () -> Void) {
        guard enabled == true else { return }
        let last = d.object(forKey: "updatesLastCheck") as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) > 20 * 3600 else { return }
        fetch { ok, _ in if ok { done() } }
    }

    /// Asks the server now. `done` gets whether it worked and, if not, why (in words for the person).
    func fetch(_ done: @escaping (Bool, String?) -> Void) {
        guard !running else { return }
        running = true
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.urlCache = nil
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 20
        cfg.httpAdditionalHeaders = ["User-Agent": "ToolpathPreview/\(Self.appVersion)"]
        let session = URLSession(configuration: cfg)
        session.dataTask(with: Self.statusURL) { data, response, error in
            var ok = false
            var why: String?
            if let error {
                why = error.localizedDescription
            } else if let h = response as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
                why = Lang.t("The server answered \(h.statusCode).", "Der Server antwortete \(h.statusCode).")
            } else if let data {
                do {
                    let s = try JSONDecoder().decode(Status.self, from: data)
                    try FileManager.default.createDirectory(at: CustomFormat.support, withIntermediateDirectories: true)
                    try data.write(to: self.cacheFile, options: .atomic)
                    self.store(s.formats ?? [])
                    self.d.set(Date(), forKey: "updatesLastCheck")
                    ok = true
                } catch {
                    why = Lang.t("The status file could not be read.", "Die Statusdatei ließ sich nicht lesen.")
                }
            }
            session.finishTasksAndInvalidate()
            DispatchQueue.main.async { self.running = false; done(ok, why) }
        }.resume()
    }

    /// Writes the server's formats; the folder then holds exactly those (a format taken off the server goes).
    private func store(_ formats: [ServerFormat]) {
        let fm = FileManager.default
        let dir = CustomFormat.serverFolder
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var keep: Set<String> = []
        for f in formats {
            // a plain file name only, never a path
            let name = f.file.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            guard !name.hasPrefix("."), name.lowercased().hasSuffix(".json"),
                  let data = try? Self.encoder.encode(f.format) else { continue }
            keep.insert(name)
            let url = dir.appendingPathComponent(name)
            if (try? Data(contentsOf: url)) != data { try? data.write(to: url, options: .atomic) }
        }
        for old in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] where old.lowercased().hasSuffix(".json") && !keep.contains(old) {
            try? fm.removeItem(at: dir.appendingPathComponent(old))
        }
    }

    // MARK: - Helpers

    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; return e }()

    /// 1.10.0 > 1.9.2; missing parts count as 0.
    static func compare(_ a: String, _ b: String) -> Int {
        let x = a.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        let y = b.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p < q ? -1 : 1 }
        }
        return 0
    }

    static func today() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
}

/// Any JSON, kept as it came (for the formats from the server).
enum JSONValue: Codable, Equatable {
    case string(String), number(Double), bool(Bool), null
    case array([JSONValue]), object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .null: try c.encodeNil()
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
