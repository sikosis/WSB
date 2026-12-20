import CryptoKit
import Foundation

package enum AssemblyTool: String, CaseIterable, Identifiable, Sendable {
    case assembler = "vasm assembler"
    case whdload = "WHDLoad includes"
    case ndk = "Amiga NDK includes"

    package var id: Self { self }
    package var selectsDirectory: Bool { self != .assembler }

    package var localPath: String {
        switch self {
        case .assembler: ".tools/vasm-2.0f/vasmm68k_mot"
        case .whdload: ".tools/WHDLoad/Include"
        case .ndk: ".tools/ndk/Include_I"
        }
    }

    private var installedPath: String {
        switch self {
        case .assembler: "vasmm68k_mot"
        case .whdload: "WHDLoad/Include"
        case .ndk: "Include_I"
        }
    }

    private var slotPrefix: String {
        switch self {
        case .assembler: "vasm-"
        case .whdload: "whdload-"
        case .ndk: "ndk-"
        }
    }

    private var archive: (address: String, checksum: String?) {
        switch self {
        case .assembler:
            ("https://codeload.github.com/siemens-mobile-hacks/vasm/tar.gz/refs/tags/v2.0f",
             "67a67f2efbcbe732345e63c087375bf15edaa57860efd5e5710756538114659d")
        case .whdload:
            ("https://www.whdload.de/whdload/WHDLoad_dev.lha", nil)
        case .ndk:
            ("https://developer.amigaos3.net/sites/default/files/downloads/2023-12/NDK3.2.lha",
             "96cabd4ad683dced632e147bf86dee0f50dcb1254386216c25c362916a6409bb")
        }
    }

    package static var installDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/WSB/Assembly Tools", isDirectory: true)
    }

    package func isUsable(at location: URL, requiresKickEmu: Bool = false) -> Bool {
        let files = FileManager.default
        let requiredFile: URL
        switch self {
        case .assembler:
            requiredFile = location
        case .whdload:
            requiredFile = location.appendingPathComponent("whdload.i")
        case .ndk:
            requiredFile = location.appendingPathComponent("exec/types.i")
        }
        let resolvedFile = requiredFile.resolvingSymlinksInPath()
        guard (try? resolvedFile.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            return false
        }
        if self == .whdload, requiresKickEmu {
            let kickSource = location.deletingLastPathComponent().appendingPathComponent("Src/sources/whdload/kick31.s")
            guard files.isReadableFile(atPath: kickSource.path) else { return false }
        }
        return self == .assembler
            ? files.isExecutableFile(atPath: requiredFile.path)
            : files.isReadableFile(atPath: requiredFile.path)
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    package func detect(
        preferred: URL?, workspace: URL, installDirectory: URL = Self.installDirectory,
        requiresKickEmu: Bool = false
    ) -> URL? {
        let files = FileManager.default
        let managed = (try? files.contentsOfDirectory(at: installDirectory, includingPropertiesForKeys: nil,
                                                      options: .skipsHiddenFiles)) ?? []
        let installed = managed.filter { $0.lastPathComponent.hasPrefix(slotPrefix) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { $0.appendingPathComponent(installedPath, isDirectory: selectsDirectory) }
        let local = workspace.appendingPathComponent(localPath, isDirectory: selectsDirectory)
        let home = files.homeDirectoryForCurrentUser
        let common: [URL]
        switch self {
        case .assembler:
            common = Self.executables(named: installedPath)
        case .whdload:
            common = ["Downloads/WHDLoad/Include", "Documents/WHDLoad/Include"].map {
                home.appendingPathComponent($0)
            }
        case .ndk:
            common = ["Downloads/Include_I", "Downloads/NDK3.2/Include_I", "Documents/NDK3.2/Include_I"].map {
                home.appendingPathComponent($0)
            }
        }
        let candidates = [preferred, local].compactMap { $0 } + installed + common
        return candidates.first { isUsable(at: $0, requiresKickEmu: requiresKickEmu) }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    package func install(
        in directory: URL = Self.installDirectory,
        fetch: @Sendable (URL, URL) async throws -> Void = AssemblyTool.download
    ) async throws -> URL {
        let files = FileManager.default
        let stage = directory.appendingPathComponent(".setup-\(UUID().uuidString)", isDirectory: true)
        let payload = stage.appendingPathComponent("payload", isDirectory: true)
        try files.createDirectory(at: payload, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: stage) }

        if self == .assembler {
            try Self.requireCommandLineTools(in: stage)
        }
        let source = stage.appendingPathComponent("download")
        try await Self.fetchArchive(archive.address, checksum: archive.checksum, to: source, fetch: fetch)

        switch self {
        case .assembler:
            try Self.run("/usr/bin/tar", ["-xf", source.path], in: stage)
            let build = stage.appendingPathComponent("vasm-2.0f", isDirectory: true)
            try Self.run("/usr/bin/make", ["CPU=m68k", "SYNTAX=mot"], in: build)
            try files.moveItem(at: build.appendingPathComponent(installedPath, isDirectory: selectsDirectory),
                               to: payload.appendingPathComponent(installedPath, isDirectory: selectsDirectory))
        case .whdload:
            try Self.run("/usr/bin/tar", ["-xf", source.path], in: payload)
        case .ndk:
            let lha = try await Self.lha(in: stage, fetch: fetch)
            try Self.run(lha.path, ["xq", source.path, "Include_I/*"], in: payload)
        }

        guard isUsable(at: payload.appendingPathComponent(installedPath, isDirectory: selectsDirectory), requiresKickEmu: true) else {
            throw BuilderError.message("The download did not contain usable \(rawValue).")
        }
        let destination = directory.appendingPathComponent(slotPrefix + UUID().uuidString, isDirectory: true)
        try files.moveItem(at: payload, to: destination)
        return destination.appendingPathComponent(installedPath, isDirectory: selectsDirectory)
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func executables(named name: String) -> [URL] {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let directories = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"]
            + path.split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        return directories.map { URL(fileURLWithPath: $0, isDirectory: true).appendingPathComponent(name) }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func lha(in stage: URL, fetch: @Sendable (URL, URL) async throws -> Void) async throws -> URL {
        if let installed = executables(named: "lha").first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) {
            return installed
        }
        try requireCommandLineTools(in: stage)
        let archive = stage.appendingPathComponent("lhasa.tar.gz")
        try await fetchArchive(
            "https://github.com/fragglet/lhasa/releases/download/v0.4.0/lhasa-0.4.0.tar.gz",
            checksum: "a7fc883c304c508562fb93fa307a4c342b0c886fcc265f28b92dc0c39220c5b3",
            to: archive, fetch: fetch
        )
        try run("/usr/bin/tar", ["-xf", archive.path], in: stage)
        let build = stage.appendingPathComponent("lhasa-0.4.0", isDirectory: true)
        try run(build.appendingPathComponent("configure").path, ["--disable-shared"], in: build)
        try run("/usr/bin/make", [], in: build)
        return build.appendingPathComponent("src/lha")
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func requireCommandLineTools(in directory: URL) throws {
        do {
            try run("/usr/bin/xcode-select", ["-p"], in: directory)
        } catch {
            throw BuilderError.message("Install Apple’s Command Line Tools by running xcode-select --install in Terminal, then try Set Up Assembly Tools again.")
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func fetchArchive(
        _ address: String, checksum: String?, to destination: URL,
        fetch: @Sendable (URL, URL) async throws -> Void
    ) async throws {
        guard let url = URL(string: address) else {
            throw BuilderError.message("Invalid download address.")
        }
        try await fetch(url, destination)
        if let checksum {
            let data = try Data(contentsOf: destination, options: .mappedIfSafe)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == checksum else {
                throw BuilderError.message("The checksum for \(url.lastPathComponent) did not match the expected release.")
            }
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    package static func download(_ url: URL, to destination: URL) async throws {
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (temporary, response) = try await URLSession.shared.download(for: request)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              response.url?.scheme == "https" else {
            throw BuilderError.message("The server did not provide a download for \(url.lastPathComponent).")
        }
        try FileManager.default.moveItem(at: temporary, to: destination)
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func run(_ executable: String, _ arguments: [String], in directory: URL) throws {
        let log = directory.appendingPathComponent(".setup.log")
        try Data().write(to: log)
        let output = try FileHandle(forWritingTo: log)
        defer {
            try? output.close()
            try? FileManager.default.removeItem(at: log)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.standardOutput = output
        process.standardError = output
        try process.run()
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            let diagnostics = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            throw BuilderError.message("\(process.executableURL?.lastPathComponent ?? executable) failed.\n\n\(diagnostics.suffix(3000))")
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


}
