import Foundation
import Testing
@testable import ApCore
import GRDB

func makeClipFile(uuid: String = "uuid-remote", session: Session? = nil, concealed: Bool = true) throws -> ClipFile {
    let sender = try makeTemporaryStore()
    let clip = try sender.record(
        content: "Thanks, I'll take a look", label: "Slack reply", concealed: concealed, uuid: uuid,
        context: claudeContext, now: Date(timeIntervalSince1970: 1_800_000_000))
    return ClipFile(host: "host-a", clip: clip, session: session)
}

let remoteSession = Session(
    sessionId: "session-1", agent: "claude-code", title: "Draft the Slack reply", firstPrompt: "write the Slack reply",
    cwd: "/work/ap", repository: "sadayuki-matsuno/ap", gitBranch: "main", transcriptPath: "/host-a/session-1.jsonl",
    terminal: "ghostty", firstSeenAt: 1_800_000_000_000, lastSeenAt: 1_800_000_000_000)

@Suite struct ClipFileTests {
    @Test func encodesAndDecodes() throws {
        let file = try makeClipFile(session: remoteSession)
        let data = try file.encoded()
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(object?["version"] as? Int == ClipFile.currentVersion)
        #expect(object?["host"] as? String == "host-a")
        #expect((object?["clip"] as? [String: Any])?["content_hash"] != nil)
        #expect(try ClipFile(data: data) == file)
    }

    @Test func rejectsANewerVersion() throws {
        var object = try JSONSerialization.jsonObject(with: try makeClipFile().encoded()) as! [String: Any]
        object["version"] = ClipFile.currentVersion + 1
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: ClipFile.UnsupportedVersion(version: ClipFile.currentVersion + 1)) { try ClipFile(data: data) }
    }

    @Test func rejectsANonPositiveVersion() throws {
        var object = try JSONSerialization.jsonObject(with: try makeClipFile().encoded()) as! [String: Any]
        object["version"] = 0
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: ClipFile.UnsupportedVersion(version: 0)) { try ClipFile(data: data) }
    }

    @Test func carriesTheSessionTitleAndPromptFromTheTranscript() throws {
        let projects = FileManager.default.temporaryDirectory.appendingPathComponent("ap-projects-\(UUID().uuidString)")
        let project = projects.appendingPathComponent("-work-ap", isDirectory: true)
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        var fixture = TranscriptFixture()
        fixture.userPrompt("u1", parent: nil, at: 0, "Write the Slack reply", promptId: "p1")
        fixture.aiTitle("Slack reply")
        try fixture.lines.joined(separator: "\n").write(
            to: project.appendingPathComponent("session-1.jsonl"), atomically: true, encoding: .utf8)

        let store = try makeTemporaryStore()
        let clip = try store.record(
            content: "Thanks!", label: nil, concealed: false, uuid: "u", context: claudeContext,
            now: TranscriptFixture.base.addingTimeInterval(5))
        let file = try ClipFile(clip: clip, store: store, projectsDirectory: projects, host: "host-a")
        #expect(file.host == "host-a")
        #expect(file.clip.uuid == "u")
        #expect(file.clip.promptSnapshot == "Write the Slack reply")
        #expect(file.session?.title == "Slack reply")
        #expect(file.session?.repository == "sadayuki-matsuno/ap")
        // The local store is left as it was (enrichment there runs as usual)
        #expect(try store.clip(id: clip.id!)?.promptSnapshot == nil)
    }

    @Test func worksWithoutATranscriptOrSession() throws {
        let store = try makeTemporaryStore()
        let clip = try store.record(
            content: "hello", label: nil, concealed: false, uuid: "u", context: humanContext, now: Date())
        let file = try ClipFile(
            clip: clip, store: store, projectsDirectory: URL(fileURLWithPath: "/nonexistent"), host: "host-a")
        #expect(file.session == nil)
        #expect(file.clip.content == "hello")
    }
}

@Suite struct ClipImportTests {
    @Test func importsTheClipWithItsContextAndHost() throws {
        let file = try makeClipFile(session: remoteSession)
        let store = try makeTemporaryStore()
        let imported = try #require(try store.importClip(file, now: Date(timeIntervalSince1970: 1_800_000_010)))
        #expect(imported.id != nil)
        let clip = try #require(try store.clip(id: imported.id!))
        #expect(clip.uuid == "uuid-remote")
        #expect(clip.content == "Thanks, I'll take a look")
        #expect(clip.label == "Slack reply")
        #expect(clip.concealed)
        #expect(clip.sourceHost == "host-a")
        #expect(clip.repository == "sadayuki-matsuno/ap")
        #expect(clip.terminal == "ghostty")
        #expect(clip.createdAt == 1_800_000_000_000)
        // The transcript is on the other Mac: nothing to enrich here
        #expect(clip.enrichState == EnrichState.done.rawValue)
        #expect(!clip.pinned)
        #expect(clip.pasteCount == 0)

        let session = try #require(try store.sessions(ids: ["session-1"])["session-1"])
        #expect(session.title == "Draft the Slack reply")
        #expect(session.repository == "sadayuki-matsuno/ap")
        #expect(session.transcriptPath == nil)
    }

    @Test func importingTheSameFileTwiceKeepsOneClip() throws {
        let file = try makeClipFile()
        let store = try makeTemporaryStore()
        let now = Date(timeIntervalSince1970: 1_800_000_010)
        #expect(try store.importClip(file, now: now) != nil)
        #expect(try store.importClip(file, now: now) == nil)
        #expect(try store.clips(sessionId: nil, limit: nil).count == 1)
    }

    @Test func createsTheSessionWhenTheFileHasNone() throws {
        let file = try makeClipFile()
        let store = try makeTemporaryStore()
        try store.importClip(file, now: Date(timeIntervalSince1970: 1_800_000_010))
        let session = try #require(try store.sessions(ids: ["session-1"])["session-1"])
        #expect(session.agent == "claude-code")
        #expect(session.title == nil)
    }

    @Test func keepsWhatTheLocalSessionAlreadyKnows() throws {
        let store = try makeTemporaryStore()
        try store.record(
            content: "local", label: nil, concealed: false, uuid: "local", context: claudeContext,
            now: Date(timeIntervalSince1970: 1_800_000_000))
        try store.updateSession(sessionId: "session-1", title: "Local title", firstPrompt: nil, transcriptPath: nil)
        try store.importClip(try makeClipFile(session: remoteSession), now: Date(timeIntervalSince1970: 1_800_000_010))
        #expect(try store.sessions(ids: ["session-1"])["session-1"]?.title == "Local title")
        #expect(try store.clips(sessionId: "session-1", limit: nil).count == 2)
    }
}

@Suite struct RemoteSendTests {
    func makeDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ap-remote-tests-\(UUID().uuidString)")
    }

    /// A PATH directory holding an executable named rex (never run: runRex is replaced)
    func makeRexPath() throws -> String {
        let directory = makeDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let rex = directory.appendingPathComponent("rex")
        try "#!/bin/sh\nexit 0\n".write(to: rex, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: rex.path)
        return directory.path
    }

    @Test func refusesOutsideARexTerminal() throws {
        let file = try makeClipFile()
        var ran = false
        #expect(throws: RemoteSend.Failure.notRexTerminal) {
            try RemoteSend.send(
                file, environment: ["PATH": try makeRexPath()], directory: makeDirectory(),
                runRex: { _, _ in ran = true; return 0 })
        }
        #expect(!ran)
    }

    @Test func refusesWhenRexIsMissing() throws {
        let file = try makeClipFile()
        let directory = makeDirectory()
        #expect(throws: RemoteSend.Failure.rexNotFound) {
            try RemoteSend.send(
                file, environment: ["PATH": "/nonexistent", "REX_BLOCK": "1"], directory: directory,
                runRex: { _, _ in 0 })
        }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func reportsAFailingRexAndRemovesTheFile() throws {
        let file = try makeClipFile()
        let directory = makeDirectory()
        #expect(throws: RemoteSend.Failure.rexFailed(status: 1)) {
            try RemoteSend.send(
                file, environment: ["PATH": try makeRexPath(), "REX_CLIENT": "PC0037"], directory: directory,
                runRex: { _, _ in 1 })
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    @Test func writesAPrivateFileAndOpensItWithRex() throws {
        let file = try makeClipFile(concealed: false)
        let directory = makeDirectory()
        let rexPath = try makeRexPath()
        var invocation: (String, [String])?
        let url = try RemoteSend.send(
            file, environment: ["PATH": "/nonexistent:" + rexPath, "REX_BLOCK": "block-1"], directory: directory,
            runRex: { executable, arguments in invocation = (executable, arguments); return 0 })

        #expect(invocation?.0 == rexPath + "/rex")
        #expect(invocation?.1 == ["open", url.path])
        #expect(url.pathExtension == "apclip")
        #expect(url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL)
        // The clip text is never on the command line
        #expect(!(invocation?.1.joined(separator: " ").contains("take a look") ?? true))
        let fileManager = FileManager.default
        #expect(try fileManager.attributesOfItem(atPath: directory.path)[.posixPermissions] as? Int == 0o700)
        #expect(try fileManager.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int == 0o600)
        #expect(try ClipFile(data: Data(contentsOf: url)) == file)
    }

    @Test func keepsAPlainClipFileAfterSending() throws {
        let file = try makeClipFile(concealed: false)
        var slept = false
        let url = try RemoteSend.send(
            file, environment: ["PATH": try makeRexPath(), "REX_BLOCK": "1"], directory: makeDirectory(),
            runRex: { _, _ in 0 }, concealedLifetime: 3, sleep: { _ in slept = true })
        #expect(!slept)
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func deletesAConcealedClipFileShortlyAfterRexReturns() throws {
        let file = try makeClipFile(concealed: true)
        var existedWhileWaiting: Bool?
        var waited: TimeInterval?
        var sentURL: URL?
        let url = try RemoteSend.send(
            file, environment: ["PATH": try makeRexPath(), "REX_BLOCK": "1"], directory: makeDirectory(),
            runRex: { _, arguments in sentURL = URL(fileURLWithPath: arguments[1]); return 0 },
            concealedLifetime: 3,
            sleep: { seconds in
                waited = seconds
                existedWhileWaiting = FileManager.default.fileExists(atPath: sentURL?.path ?? "")
            })
        #expect(waited == 3)
        #expect(existedWhileWaiting == true)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
}

@Suite struct SenderNameTests {
    @Test func prefersTheComputerName() {
        #expect(RemoteSend.senderName(computerName: { "Sadayuki's MacBook Pro" }, hostName: { "Mac.local" }) == "Sadayuki's MacBook Pro")
    }

    @Test func fallsBackToTheShortHostName() {
        #expect(RemoteSend.senderName(computerName: { nil }, hostName: { "Mac.local" }) == "Mac")
        #expect(RemoteSend.senderName(computerName: { "" }, hostName: { "build-box" }) == "build-box")
        #expect(RemoteSend.senderName(computerName: { nil }, hostName: { nil }) == "remote")
    }
}
