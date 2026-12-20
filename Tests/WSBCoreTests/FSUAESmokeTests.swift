import Darwin
import Foundation
import Testing
@testable import WSBCore

private let smokeEnvironment = ProcessInfo.processInfo.environment
private let recordingVersion = "3.1.66"
private let f10Event: UInt32 = 138

@Test(.enabled(if: smokeEnvironment["WSB_FS_UAE_SMOKE"] == "1"))
func startsAndQuitsAmigaDOSSlaveInFSUAE() async throws {
    try await runFSUAESmokeTest(waitForF10: false)
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test(.enabled(if: smokeEnvironment["WSB_FS_UAE_F10_SMOKE"] == "1"))
func f10QuitsAmigaDOSSlaveInFSUAE() async throws {
    try await runFSUAESmokeTest(waitForF10: true)
}
//---------------------------------------------------------------------------------------------------------------------------------//


private func runFSUAESmokeTest(waitForF10: Bool) async throws {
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
    let guestDefines = waitForF10 ? ["-DWAIT_FOR_F10=1"] : []
    var hostDefines = ["-DHOST_MARKER=1"]
    if waitForF10 { hostDefines.append("-DREPORT_EXIT_STATUS=1") }
    let launching = projectDirectory.appendingPathComponent("WSBLaunching")
    var fixtures = [(guest, guestDefines), (returned, hostDefines)]
    if waitForF10 { fixtures.append((launching, ["-DLAUNCHING_MARKER=1"])) }
    for (output, defines) in fixtures {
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
    // The F10 runner records WHDLoad's status even when the shell would stop on an error.
    if waitForF10 {
        try files.copyItem(at: launching, to: drive.appendingPathComponent("C/WSBLaunching"))
    }
    let command = waitForF10 ? "CD SYS:Game\nC:WSBLaunching\n" : boot
    try (command + "C:WSBReturned\n").write(to: startup, atomically: true, encoding: .utf8)

    let binary = try smokePath("WSB_FS_UAE_BINARY")
    let started = drive.appendingPathComponent("Game/data/wsb-started")
    let returnedToShell = drive.appendingPathComponent("wsb-returned")
    guard waitForF10 else {
        let emulator = try startEmulator(binary, config: config, scratch: scratch)
        defer { stopEmulator(emulator) }
        try await waitForMarker(started, emulator: emulator, logsIn: scratch)
        try await waitForMarker(returnedToShell, emulator: emulator, logsIn: scratch)
        return
    }

    let recording = scratch.appendingPathComponent("f10.recording")
    let cleanDrive = scratch.appendingPathComponent("CleanDrive", isDirectory: true)
    try files.copyItem(at: drive, to: cleanDrive)
    do {
        let emulator = try startEmulator(binary, config: config, scratch: scratch, recording: recording)
        defer { stopEmulator(emulator) }
        try await waitForMarker(drive.appendingPathComponent("wsb-launching"), emulator: emulator, logsIn: scratch)
        // Let the slave reach the fixture. Its start marker is flushed by WHDLoad on quit.
        try await Task.sleep(for: .seconds(5))
        try #require(emulator.isRunning && !files.fileExists(atPath: returnedToShell.path),
                     "The fixture exited before FS-UAE received any keyboard input.")
        let emulatorLog = scratch.appendingPathComponent("Cache/Logs/fs-uae.log.txt")
        let log = try String(contentsOf: emulatorLog, encoding: .utf8)
        guard log.contains("FS-UAE \(recordingVersion) (") else {
            throw BuilderError.message("The F10 test uses the input recording format and event IDs of FS-UAE \(recordingVersion).")
        }
    }

    try appendF10(to: recording)
    try files.removeItem(at: drive)
    try files.moveItem(at: cleanDrive, to: drive)
    let emulator = try startEmulator(binary, config: config, scratch: scratch, recording: recording)
    defer { stopEmulator(emulator) }
    try await waitForMarker(started, emulator: emulator, logsIn: scratch)
    let result = try await waitForMarker(returnedToShell, emulator: emulator, logsIn: scratch, exitStatus: true)
    let status = result.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    let whdloadLog = (try? String(contentsOf: drive.appendingPathComponent("wsb-whdload.log"), encoding: .isoLatin1)) ?? ""
    #expect(status == 0, "WHDLoad returned status \(status) after F10. \(whdloadLog)")
    stopEmulator(emulator)
    let playback = try String(contentsOf: scratch.appendingPathComponent("emulator.log"), encoding: .utf8)
    #expect(playback.contains("event: \(f10Event) state: 1"))
    #expect(playback.contains("event: \(f10Event) state: 0"))
}
//---------------------------------------------------------------------------------------------------------------------------------//


// FS-UAE 3.1.66 writes three big-endian words per input-free frame:
// the frame number, random-state checksum and machine-state checksum.
private func appendF10(to recording: URL) throws {
    var frames = try Data(contentsOf: recording)
    let holdFrames = 8
    guard frames.count > holdFrames * 12, frames.count.isMultiple(of: 12),
          stride(from: 0, to: frames.count, by: 12).allSatisfy({
              frames[$0] & 0x80 == 0x80 && frames[$0 + 4] == 0x10 && frames[$0 + 8] == 0x08
          }) else {
        throw BuilderError.message("Expected an FS-UAE recording with frames and no keyboard or joystick input.")
    }
    // FS-UAE polls at scanline 63. Use separate frames so the emulated
    // keyboard sees a full keypress, including release.
    let press = [UInt32(0x4000_003f), 0x2001_0000 | f10Event]
    let release = [UInt32(0x4000_003f), 0x2000_0000 | f10Event]
    let pressBytes = press.flatMap { event in withUnsafeBytes(of: event.bigEndian, Array.init) }
    let releaseBytes = release.flatMap { event in withUnsafeBytes(of: event.bigEndian, Array.init) }
    frames.insert(contentsOf: pressBytes, at: frames.count - holdFrames * 12)
    frames.append(contentsOf: releaseBytes)
    try frames.write(to: recording, options: .atomic)
}
//---------------------------------------------------------------------------------------------------------------------------------//


private func startEmulator(
    _ binary: URL, config: URL, scratch: URL, recording: URL? = nil
) throws -> Process {
    let emulator = Process()
    emulator.executableURL = binary
    emulator.arguments = [config.path, "--base-dir=\(scratch.path)", "--fullscreen=0"]
    if let recording {
        emulator.arguments?.append(contentsOf: ["--record=\(recording.path)", "--jit-compiler=0"])
    }
    let log = scratch.appendingPathComponent("emulator.log")
    try Data().write(to: log)
    let output = try FileHandle(forWritingTo: log)
    defer { try? output.close() }
    emulator.standardOutput = output
    emulator.standardError = output
    try emulator.run()
    return emulator
}
//---------------------------------------------------------------------------------------------------------------------------------//


private func smokePath(_ name: String) throws -> URL {
    guard let path = smokeEnvironment[name], !path.isEmpty else {
        throw BuilderError.message("Set \(name) to run the FS-UAE smoke test.")
    }
    return URL(fileURLWithPath: path).standardizedFileURL
}
//---------------------------------------------------------------------------------------------------------------------------------//


@discardableResult
private func waitForMarker(
    _ marker: URL, emulator: Process, logsIn scratch: URL, exitStatus: Bool = false
) async throws -> Data {
    let clock = ContinuousClock()
    let deadline = clock.now + .seconds(45)
    let expected = Data("WSB\n".utf8)
    while true {
        if let data = try? Data(contentsOf: marker), exitStatus ? data.count == 4 : data == expected {
            return data
        }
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


