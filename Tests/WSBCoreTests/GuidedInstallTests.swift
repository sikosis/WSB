import Foundation
import Testing
@testable import WSBCore

@Test(arguments: [false, true])
func buildsGuidedInstallWithItsExecutableAndAssets(_ alreadyInDataFolder: Bool) throws {
    let files = FileManager.default
    let workspace = files.temporaryDirectory.appendingPathComponent("WSB-Guided-\(UUID().uuidString)")
    let input = workspace.appendingPathComponent(alreadyInDataFolder ? "Original/data" : "Original")
    let assets = input.appendingPathComponent("assets")
    try files.createDirectory(at: assets, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: workspace) }
    let program = input.appendingPathComponent("Game")
    let executableBytes = Data([0, 0, 3, 0xf3, 1])
    try executableBytes.write(to: program)
    try Data("level".utf8).write(to: assets.appendingPathComponent("level.dat"))

    let tools = try guidedTools(in: workspace, succeeds: true)
    let destination = workspace.appendingPathComponent("Game WHDLoad")
    let install = GuidedInstall(executable: program, assets: alreadyInDataFolder ? [] : [assets],
                                project: guidedProject)
    let result = try install.build(in: destination, assembler: tools, includes: workspace, ndk: workspace)

    #expect(result.source.path == destination.appendingPathComponent("Game.s").path)
    #expect(result.slave.path == destination.appendingPathComponent("Game.slave").path)
    #expect(try String(contentsOf: result.source, encoding: .utf8).contains("whdload/kick31.s"))
    #expect(try Data(contentsOf: result.slave) == Data([0, 0, 3, 0xf3]))
    #expect(try Data(contentsOf: destination.appendingPathComponent("data/Game")) == executableBytes)
    #expect(try Data(contentsOf: destination.appendingPathComponent("data/assets/level.dat")) == Data("level".utf8))
    #expect(try Data(contentsOf: program) == executableBytes)

    #expect(throws: BuilderError.self) {
        try install.build(in: destination, assembler: tools, includes: workspace, ndk: workspace)
    }
    #expect(try Data(contentsOf: result.slave) == Data([0, 0, 3, 0xf3]))
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test func guidedInstallRejectsInvalidInputsAndCleansUpFailedBuilds() throws {
    let files = FileManager.default
    let workspace = files.temporaryDirectory.appendingPathComponent("WSB-Guided-\(UUID().uuidString)")
    try files.createDirectory(at: workspace, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: workspace) }
    let program = workspace.appendingPathComponent("Game")
    let destination = workspace.appendingPathComponent("Install")
    let tools = try guidedTools(in: workspace, succeeds: false)
    let install = GuidedInstall(executable: program, assets: [], project: guidedProject)

    try Data("source code".utf8).write(to: program)
    #expect(throws: BuilderError.self) { try GuidedInstall.validateExecutable(program) }
    try Data([0, 0, 3, 0xf3]).write(to: program)

    let recursive = GuidedInstall(executable: program, assets: [workspace], project: guidedProject)
    #expect(throws: BuilderError.self) {
        try recursive.build(in: destination, assembler: tools, includes: workspace, ndk: workspace)
    }
    #expect(throws: BuilderError.self) {
        try install.build(in: destination, assembler: tools, includes: workspace, ndk: workspace)
    }
    #expect(!files.fileExists(atPath: destination.path))
    #expect(try files.contentsOfDirectory(atPath: workspace.path).allSatisfy { !$0.hasPrefix(".wsb-") })
}
//---------------------------------------------------------------------------------------------------------------------------------//


private let guidedProject = SlaveProject(
    name: "Game", copyright: "", info: "", baseMemory: 2_097_152, expansionMemory: 2_097_152,
    dosFiles: DOSFiles(executable: "Game", requiresAGA: false)
)

private func guidedTools(in workspace: URL, succeeds: Bool) throws -> URL {
    let files = FileManager.default
    let assembler = workspace.appendingPathComponent("vasm")
    let exec = workspace.appendingPathComponent("exec")
    try files.createDirectory(at: exec, withIntermediateDirectories: false)
    try Data().write(to: workspace.appendingPathComponent("whdload.i"))
    try Data().write(to: exec.appendingPathComponent("types.i"))
    let body = succeeds ? """
        while [ "$1" != "-o" ]; do shift; done
        printf '\\000\\000\\003\\363' > "$2"
        """ : "exit 7"
    try ("#!/bin/sh\n" + body + "\n").write(to: assembler, atomically: true, encoding: .utf8)
    try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: assembler.path)
    return assembler
}
//---------------------------------------------------------------------------------------------------------------------------------//


