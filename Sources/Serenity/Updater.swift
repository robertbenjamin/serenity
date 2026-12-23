import CryptoKit
import Foundation
import SerenityCore

nonisolated enum Updater {
    enum Failure: Error {
        case download
        case install
    }

    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    static func releaseNotes(for version: String) -> URL? {
        URL(string: "https://github.com/robertbenjamin/serenity/releases/tag/v\(version)")
    }

    private static let folder = URL.cachesDirectory.appending(path: "com.robertbenjamin.Serenity.update")

    /// Downloads the newest release. Nil when this version is the newest.
    static func download() async throws -> Release? {
        let (response, _) = try await URLSession.shared.data(from: Release.latest)
        guard let release = try Release(response: response, newerThan: current) else {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
        let file = file(release)
        if (try? sha256(file)) == release.sha256 { return release }
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let (download, _) = try await URLSession.shared.download(from: release.package)
        try FileManager.default.moveItem(at: download, to: file)
        guard try sha256(file) == release.sha256 else { throw Failure.download }
        return release
    }

    /// Asks for the password and installs. On success the installer restarts Serenity, so this may never return.
    /// Cancelling the password is not a failure.
    static func install(_ release: Release) async throws {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let process = Process()
                    let errors = Pipe()
                    process.executableURL = URL(filePath: "/usr/bin/osascript")
                    process.arguments = ["-e", """
                    on run argv
                        do shell script "/bin/sh -c " & quoted form of item 1 of argv & " sh " & ¬
                            quoted form of item 2 of argv & " " & item 3 of argv ¬
                            with prompt "Serenity wants to install an update." with administrator privileges
                    end run
                    """, script, file(release).path, release.sha256]
                    process.standardOutput = FileHandle.nullDevice
                    process.standardError = errors
                    try process.run()
                    let message = try errors.fileHandleForReading.readToEnd() ?? Data()
                    process.waitUntilExit()
                    guard process.terminationStatus == 0 || String(decoding: message, as: UTF8.self).contains("(-128)") else {
                        throw Failure.install
                    }
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    // The checksum is taken from a copy only root can change: the download could be swapped after a check.
    // The installer stops Serenity, which started it, so it runs in its own process group to survive that.
    private static let script = """
    set -eum
    copy="$(mktemp -d /private/tmp/serenity-update.XXXXXX)"
    (
      trap '' HUP TERM
      trap 'rm -rf "$copy"' EXIT
      cp "$1" "$copy/Serenity.pkg"
      echo "$2  $copy/Serenity.pkg" | /usr/bin/shasum -a 256 -c -
      /usr/sbin/installer -pkg "$copy/Serenity.pkg" -target /
    ) > /dev/null 2>&1 &
    wait $!
    """

    private static func file(_ release: Release) -> URL {
        folder.appending(path: "Serenity-\(release.version).pkg")
    }

    private static func sha256(_ file: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
    }
}
