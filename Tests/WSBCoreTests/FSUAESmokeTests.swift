import Darwin
import Foundation
import Testing
@testable import WSBCore

private let smokeEnvironment = ProcessInfo.processInfo.environment

@Test(.enabled(if: smokeEnvironment["WSB_FS_UAE_SMOKE"] == "1"))
func startsAndQuitsAmigaDOSSlaveInFSUAE() async throws {
    let files = FileManager.default
    let scratch = files.temporaryDirectory.appendingPathComponent("WSB-Smoke-\(UUID().uuidString)", isDirectory: true)
    let projectDirectory = scratch.appendingPathComponent("Project", isDirectory: true)
    let data = projectDirectory.appendingPathComponent("data", isDirectory: true)
    try files.createDirectory(at: data, withIntermediateDirectories: true)
    defer {
        if smokeEnvironment["WSB_KEEP_FS_UAE_SMOKE"] == "1" {
            print("FS-UAE smoke files: \(scratch.path)")
        } else {
            try? files.removeItem(at: scratch)
        }
    }

    let assembler = try smokePath("WSB_VASM")
    let includes = try smokePath("WSB_WHDLOAD_INCLUDE")
    let ndk = try smokePath("WSB_NDK_INCLUDE")
    let kickstarts = try smokePath("WSB_FS_UAE_KICKSTARTS")
    guard FSUAERun.hasKickstartPair(in: kickstarts) else {
        throw BuilderError.message("WSB_FS_UAE_KICKSTARTS needs a readable Kickstart 3.1 ROM and matching RTB.")
    }

    let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/FSUAEMarker.s")
    let guest = data.appendingPathComponent("WSBMarker")
    let returned = projectDirectory.appendingPathComponent("WSBReturned")
    for (output, defines) in [(guest, []), (returned, ["-DHOST_MARKER=1"])] {
        let process = Process()
        process.executableURL = assembler
        process.arguments = ["-m68000", "-Fhunkexe", "-nosym", "-o", output.path] + defines + [fixture.path]
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationReason == .exit && process.terminationStatus == 0)
    }

    let project = SlaveProject(name: "WSB smoke test", copyright: "", info: "", baseMemory: 2_097_152,
                               expansionMemory: 2_097_152, dosFiles: DOSFiles(executable: "WSBMarker", requiresAGA: true))
    let source = projectDirectory.appendingPathComponent("Smoke.s")
    let slave = projectDirectory.appendingPathComponent("Smoke.slave")
    try project.assembly().write(to: source, atomically: true, encoding: .utf8)
    try Assembler.build(source: source, output: slave, executable: assembler, includes: includes, ndk: ndk)
    let run = FSUAERun(slave: slave, profile: try smokePath("WSB_FS_UAE_PROFILE"),
                       whdload: includes.deletingLastPathComponent().appendingPathComponent("C/WHDLoad"),
                       kickstarts: kickstarts)
    let config = try run.prepare(in: scratch)

    let drive = scratch.appendingPathComponent("Drive")
    try files.copyItem(at: returned, to: drive.appendingPathComponent("C/WSBReturned"))
    let startup = drive.appendingPathComponent("S/startup-sequence")
    let boot = try String(contentsOf: startup, encoding: .utf8)
    try (boot + "C:WSBReturned\n").write(to: startup, atomically: true, encoding: .utf8)

    let emulator = Process()
    emulator.executableURL = try smokePath("WSB_FS_UAE_BINARY")
    emulator.arguments = [config.path, "--base-dir=\(scratch.path)", "--fullscreen=0"]
    let log = scratch.appendingPathComponent("emulator.log")
    try Data().write(to: log)
    let logOutput = try FileHandle(forWritingTo: log)
    defer { try? logOutput.close() }
    emulator.standardOutput = logOutput
    emulator.standardError = logOutput
    try emulator.run()
    defer { stopEmulator(emulator) }

    let started = drive.appendingPathComponent("Game/data/wsb-started")
    let returnedToShell = drive.appendingPathComponent("wsb-returned")
    try await waitForMarker(started, emulator: emulator, logsIn: scratch)
    try await waitForMarker(returnedToShell, emulator: emulator, logsIn: scratch)
}
//---------------------------------------------------------------------------------------------------------------------------------//


private func smokePath(_ name: String) throws -> URL {
    guard let path = smokeEnvironment[name], !path.isEmpty else {
        throw BuilderError.message("Set \(name) to run the FS-UAE smoke test.")
    }
    return URL(fileURLWithPath: path).standardizedFileURL
}
//---------------------------------------------------------------------------------------------------------------------------------//


private func waitForMarker(_ marker: URL, emulator: Process, logsIn scratch: URL) async throws {
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(45)
    let expected = Data("WSB\n".utf8)
    while (try? Data(contentsOf: marker)) != expected {
        guard emulator.isRunning, clock.now < deadline else {
            let logs = ["emulator.log", "Cache/Logs/fs-uae.log.txt"].compactMap {
                try? String(contentsOf: scratch.appendingPathComponent($0), encoding: .utf8)
            }
            let diagnostics = logs.map { String($0.suffix(1500)) }.joined(separator: "\n")
            throw BuilderError.message("FS-UAE did not produce \(marker.lastPathComponent).\n\(diagnostics)")
        }
        try await Task.sleep(for: .milliseconds(150))
    }
}
//---------------------------------------------------------------------------------------------------------------------------------//


private func stopEmulator(_ emulator: Process) {
    guard emulator.isRunning else { return }
    emulator.terminate()
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(2)
    while emulator.isRunning, clock.now < deadline {
        Thread.sleep(forTimeInterval: 0.05)
    }
    if emulator.isRunning {
        kill(emulator.processIdentifier, SIGKILL)
    }
    emulator.waitUntilExit()
}
//---------------------------------------------------------------------------------------------------------------------------------//


