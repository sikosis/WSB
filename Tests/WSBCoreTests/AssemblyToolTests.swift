import Foundation
import Testing
@testable import WSBCore

@Test func detectsConfiguredToolsAndFallsBackWhenTheyAreMissing() throws {
    let files = FileManager.default
    let workspace = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let local = workspace.appendingPathComponent(AssemblyTool.whdload.localPath, isDirectory: true)
    let custom = workspace.appendingPathComponent("Custom/Include", isDirectory: true)
    let tools = workspace.appendingPathComponent("Managed", isDirectory: true)
    try files.createDirectory(at: local, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: workspace) }
    try files.createDirectory(at: custom, withIntermediateDirectories: true)
    try Data().write(to: local.appendingPathComponent("whdload.i"))
    try Data().write(to: custom.appendingPathComponent("whdload.i"))

    #expect(AssemblyTool.whdload.detect(preferred: custom, workspace: workspace, installDirectory: tools) == custom)
    try files.removeItem(at: custom.appendingPathComponent("whdload.i"))
    #expect(AssemblyTool.whdload.detect(preferred: custom, workspace: workspace, installDirectory: tools) == local)
    #expect(!AssemblyTool.whdload.isUsable(at: local, requiresKickEmu: true))
    #expect(!AssemblyTool.assembler.isUsable(at: local))
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test func installsAndRediscoversWHDLoadFromAnArchive() async throws {
    let files = FileManager.default
    let workspace = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let package = workspace.appendingPathComponent("WHDLoad", isDirectory: true)
    let includes = package.appendingPathComponent("Include", isDirectory: true)
    let kickSources = package.appendingPathComponent("Src/sources/whdload", isDirectory: true)
    let tools = workspace.appendingPathComponent("Managed", isDirectory: true)
    let archive = workspace.appendingPathComponent("fixture.tar")
    try files.createDirectory(at: includes, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: workspace) }
    try files.createDirectory(at: kickSources, withIntermediateDirectories: true)
    try Data().write(to: includes.appendingPathComponent("whdload.i"))
    try Data().write(to: kickSources.appendingPathComponent("kick31.s"))

    let tar = Process()
    tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
    tar.currentDirectoryURL = workspace
    tar.arguments = ["-cf", archive.path, "WHDLoad"]
    try tar.run()
    tar.waitUntilExit()
    try #require(tar.terminationStatus == 0)

    let installed = try await AssemblyTool.whdload.install(in: tools) { url, destination in
        #expect(url.lastPathComponent == "WHDLoad_dev.lha")
        try FileManager.default.copyItem(at: archive, to: destination)
    }
    let detected = AssemblyTool.whdload.detect(preferred: nil, workspace: workspace,
                                               installDirectory: tools, requiresKickEmu: true)
    #expect(detected?.resolvingSymlinksInPath().path == installed.resolvingSymlinksInPath().path)
    #expect(try files.contentsOfDirectory(atPath: tools.path).count == 1)
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test func rejectsAnUnverifiedNDKArchiveAndCleansUpTheStagingDirectory() async throws {
    let files = FileManager.default
    let tools = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? files.removeItem(at: tools) }

    await #expect(throws: BuilderError.self) {
        try await AssemblyTool.ndk.install(in: tools) { _, destination in
            try Data("invalid archive".utf8).write(to: destination)
        }
    }
    #expect(try files.contentsOfDirectory(atPath: tools.path).isEmpty)
}
//---------------------------------------------------------------------------------------------------------------------------------//


