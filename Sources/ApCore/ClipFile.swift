import Foundation
import SystemConfiguration

/// A clip sent to another Mac as a `.apclip` file (`ap --remote`), imported into the history there by Ap.app.
/// JSON with snake_case keys: `version`, `host` (the sending Mac), `clip` (a Clip row) and `session` (its session, if any)
public struct ClipFile: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let fileExtension = "apclip"

    public struct UnsupportedVersion: Error, Equatable, CustomStringConvertible {
        public let version: Int
        public var description: String {
            "the .apclip file is version \(version); this Ap reads up to version \(ClipFile.currentVersion) (update Ap)"
        }
    }

    public var version: Int
    public var host: String
    public var clip: Clip
    public var session: Session?

    public init(host: String, clip: Clip, session: Session?) {
        version = Self.currentVersion
        self.host = host
        self.clip = clip
        self.session = session
    }

    /// The transcript stays on this Mac, so the other Mac can't enrich the clip. The session title and the prompt in
    /// effect when the clip was made are read now and travel with it (enrichment of the local clip is untouched)
    public init(clip: Clip, store: ClipStore, projectsDirectory: URL, host: String) throws {
        var clip = clip
        var session = try clip.sessionId.flatMap { try store.sessions(ids: [$0])[$0] }
        if let sessionId = clip.sessionId,
           let transcript = Enricher.transcriptURL(sessionId: sessionId, projectsDirectory: projectsDirectory)
            .flatMap({ try? Transcript(contentsOf: $0) }) {
            if var known = session {
                known.title = known.title ?? transcript.title
                known.firstPrompt = known.firstPrompt ?? transcript.firstPrompt
                session = known
            }
            clip.promptSnapshot = clip.promptSnapshot ?? transcript.latestPrompt(atOrBefore: clip.createdAt)
        }
        self.init(host: host, clip: clip, session: session)
    }

    /// Throws UnsupportedVersion for a file written by a newer ap, before trying to read its body
    public init(data: Data) throws {
        struct Header: Decodable { let version: Int }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let version = try decoder.decode(Header.self, from: data).version
        guard (1...Self.currentVersion).contains(version) else { throw UnsupportedVersion(version: version) }
        self = try decoder.decode(Self.self, from: data)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

/// `ap --remote`: writes a ClipFile to a private directory and runs `rex open <file>`, which downloads it to the Mac
/// whose Rex app owns this terminal and opens it there with Ap.app. The clip text only travels inside the file
public enum RemoteSend {
    public enum Failure: Error, Equatable, CustomStringConvertible {
        case notRexTerminal
        case rexNotFound
        case rexFailed(status: Int32)

        public var description: String {
            switch self {
            case .notRexTerminal: "this is not a Rex terminal (neither REX_BLOCK nor REX_CLIENT is set)"
            case .rexNotFound: "rex was not found on PATH"
            case .rexFailed(let status):
                "rex open failed (exit status \(status)); is Remote Control on in the Rex app you are connected from?"
            }
        }
    }

    /// Sent files older than this are deleted on the next send (rex has long fetched them by then)
    static let keepSentFiles: TimeInterval = 3600
    /// rex open waits for the other Mac; don't hang the caller if it never answers
    static let rexTimeout: TimeInterval = 30

    /// A concealed clip's file is deleted this long after rex open returns (rex has finished reading it by then)
    public static let concealedFileLifetime: TimeInterval = 3

    /// The name the other Mac shows as the sender: the computer name from System Settings, else the short host name
    /// (gethostname without .local), else "remote"
    public static func senderName(
        computerName: () -> String? = { SCDynamicStoreCopyComputerName(nil, nil) as String? },
        hostName: () -> String? = {
            var buffer = [CChar](repeating: 0, count: 256)
            return gethostname(&buffer, buffer.count) == 0
                ? String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self) : nil
        }
    ) -> String {
        if let name = computerName(), !name.isEmpty { return name }
        guard let name = hostName(), !name.isEmpty else { return "remote" }
        return name.hasSuffix(".local") ? String(name.dropLast(6)) : name
    }

    /// ap-remote in the per-user temporary directory (/var/folders/.../T, already private to the user)
    public static func defaultDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ap-remote", isDirectory: true)
    }

    /// Returns the written file. Nothing is written when this is not a Rex terminal or rex is missing, and the file is
    /// removed again when rex fails. The file of a concealed clip is also removed concealedLifetime seconds after rex
    /// succeeds (the returned URL is then gone); other files stay until a later send cleans them up
    @discardableResult
    public static func send(
        _ file: ClipFile, environment: [String: String], directory: URL,
        runRex: (String, [String]) throws -> Int32 = runRex,
        concealedLifetime: TimeInterval = concealedFileLifetime,
        sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
    ) throws -> URL {
        guard [environment["REX_BLOCK"], environment["REX_CLIENT"]].contains(where: { !($0 ?? "").isEmpty }) else {
            throw Failure.notRexTerminal
        }
        let fileManager = FileManager.default
        guard let rex = (environment["PATH"] ?? "").split(separator: ":")
            .map({ URL(fileURLWithPath: String($0)).appendingPathComponent("rex").path })
            .first(where: { fileManager.isExecutableFile(atPath: $0) })
        else { throw Failure.rexNotFound }

        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // createDirectory leaves an existing directory's mode alone
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let cutoff = Date().addingTimeInterval(-keepSentFiles)
        for old in (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        where old.pathExtension == ClipFile.fileExtension
            && ((try? old.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) < cutoff {
            try? fileManager.removeItem(at: old)
        }

        let url = directory.appendingPathComponent("\(file.clip.uuid).\(ClipFile.fileExtension)")
        guard fileManager.createFile(atPath: url.path, contents: try file.encoded(), attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: url.path])
        }
        let status: Int32
        do {
            status = try runRex(rex, ["open", url.path])
        } catch {
            try? fileManager.removeItem(at: url)
            throw error
        }
        guard status == 0 else {
            try? fileManager.removeItem(at: url)
            throw Failure.rexFailed(status: status)
        }
        if file.clip.concealed {
            sleep(concealedLifetime)
            try? fileManager.removeItem(at: url)
        }
        return url
    }

    /// Runs rex with its output on stderr (ap's stdout stays empty), terminating it after rexTimeout
    public static func runRex(_ executable: String, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.standardError
        process.standardError = FileHandle.standardError
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        if finished.wait(timeout: .now() + rexTimeout) == .timedOut, process.isRunning {
            process.terminate()
        }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
