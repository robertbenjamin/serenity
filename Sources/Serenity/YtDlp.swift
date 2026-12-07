import Foundation
import SerenityCore

nonisolated enum YtDlp {
    enum Failure: Error {
        case notBundled
        case exit(Int32)
    }

    static let folder = Store.root.appending(path: "yt-dlp")
    static let isProtected = FileManager.default.isExecutableFile(atPath: GuardInfo.ytDlp)
    static let binary = isProtected ? URL(filePath: GuardInfo.ytDlp) : folder.appending(path: "yt-dlp_macos")

    static func install() async throws {
        guard !FileManager.default.isExecutableFile(atPath: binary.path) else { return }
        guard let archive = Bundle.main.url(forResource: "yt-dlp_macos", withExtension: "zip") else {
            throw Failure.notBundled
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try await launch(URL(filePath: "/usr/bin/ditto"), ["-x", "-k", archive.path, folder.path])
    }

    static func channel(_ key: String) async throws -> ChannelData {
        let url = "https://www.youtube.com/\(key)"
        let listing = try await run(["--flat-playlist", "--print", "%(id)s %(playlist_channel_id)s %(playlist_uploader_id)s", url])
        var data = ChannelData()
        for line in listing.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ")
            guard let id = fields.first else { continue }
            data.videos.insert(String(id))
            if data.id == nil, fields.count > 1, fields[1] != "NA" { data.id = String(fields[1]) }
            if data.handle == nil, fields.count > 2, fields[2].hasPrefix("@") { data.handle = String(fields[2]) }
        }
        if let playlists = try? await run(["--flat-playlist", "--print", "id", url + "/playlists"]) {
            data.playlists = Set(playlists.split(whereSeparator: \.isNewline).map(String.init))
        }
        return data
    }

    static func channelID(ofVideo id: String) async throws -> String {
        try await run(["--print", "channel_id", "https://www.youtube.com/watch?v=\(id)"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func update() async throws {
        if !isProtected { _ = try await run(["-U"]) }
    }

    private static func run(_ arguments: [String]) async throws -> String {
        try await install()
        return try await launch(binary, ["--ignore-config", "--socket-timeout", "20", "--no-warnings"] + arguments)
    }

    private static func launch(_ executable: URL, _ arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                do {
                    let process = Process()
                    let pipe = Pipe()
                    process.executableURL = executable
                    process.arguments = arguments
                    process.standardOutput = pipe
                    process.standardError = FileHandle.nullDevice
                    try process.run()
                    let output = try pipe.fileHandleForReading.readToEnd() ?? Data()
                    process.waitUntilExit()
                    guard process.terminationStatus == 0 else { throw Failure.exit(process.terminationStatus) }
                    continuation.resume(returning: String(decoding: output, as: UTF8.self))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
