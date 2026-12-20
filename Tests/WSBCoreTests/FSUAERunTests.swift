import Foundation
import Testing
@testable import WSBCore

@Test func stagesA4000LaunchWithoutMountingProfileDrives() throws {
    let files = FileManager.default
    let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let install = directory.appendingPathComponent("Install")
    let data = install.appendingPathComponent("data")
    let kickstarts = directory.appendingPathComponent("Kickstarts")
    let scratch = directory.appendingPathComponent("Scratch")
    try files.createDirectory(at: data, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: directory) }
    try files.createDirectory(at: kickstarts, withIntermediateDirectories: true)
    let slave = install.appendingPathComponent("Example Game.slave")
    let profile = directory.appendingPathComponent("A4000.fs-uae")
    let whdload = directory.appendingPathComponent("WHDLoad")
    let rom = directory.appendingPathComponent("Host ROM")
    let contents = Data([1, 2, 3])
    for file in [slave, whdload, rom, data.appendingPathComponent("Game")] {
        try contents.write(to: file)
    }
    try contents.write(to: kickstarts.appendingPathComponent("kick40068.A4000"))
    try contents.write(to: kickstarts.appendingPathComponent("kick40068.A4000.RTB"))
    try contents.write(to: kickstarts.appendingPathComponent("kick40068.A1200"))
    let profileText = """
        [fs-uae]
        amiga_model = A4000
        cpu = 68EC040
        joystick_port_1 = none
        kickstart_file = Host ROM
        hard_drive_0 = /original/System
        hard_drive_1 = /original/Games
        floppy_drive_0 = /original/boot.adf
        base_dir = /original/FS-UAE
        """
    try Data(profileText.utf8).write(to: profile)

    let run = FSUAERun(slave: slave, profile: profile, whdload: whdload, kickstarts: kickstarts)
    let generated = try run.prepare(in: scratch)
    let config = try String(contentsOf: generated, encoding: .utf8)
    #expect(config.contains("amiga_model = A4000"))
    #expect(config.contains("cpu = 68EC040"))
    #expect(config.contains("joystick_port_1 = keyboard"))
    #expect(config.contains("keyboard_key_space = action_joy_1_fire_button"))
    #expect(config.contains("kickstart_file = \(rom.path)"))
    #expect(config.contains("hard_drive_0 = \(scratch.path)/Drive"))
    #expect(!config.contains("/original/"))
    #expect(config.contains("end_config = 1"))
    #expect(try String(contentsOf: profile, encoding: .utf8) == profileText)
    #expect(try Data(contentsOf: scratch.appendingPathComponent("Drive/Game/Test.slave")) == contents)
    #expect(try Data(contentsOf: scratch.appendingPathComponent("Drive/Game/data/Game")) == contents)
    #expect(try Data(contentsOf: scratch.appendingPathComponent("Drive/C/WHDLoad")) == contents)
    #expect(files.fileExists(atPath: scratch.appendingPathComponent("Drive/Devs/Kickstarts/kick40068.A4000.RTB").path))
    #expect(!files.fileExists(atPath: scratch.appendingPathComponent("Drive/Devs/Kickstarts/kick40068.A1200").path))
    let boot = try String(contentsOf: scratch.appendingPathComponent("Drive/S/startup-sequence"), encoding: .utf8)
    #expect(boot.contains("C:WHDLoad Test.slave"))
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test func reportsMissingHostROMBeforeStaging() throws {
    let files = FileManager.default
    let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: directory) }

    let profile = directory.appendingPathComponent("A4000.fs-uae")
    let whdload = directory.appendingPathComponent("WHDLoad")
    try Data("amiga_model = A4000\nkickstart_file = missing.rom\n".utf8).write(to: profile)
    try Data().write(to: whdload)
    let run = FSUAERun(slave: directory.appendingPathComponent("Test.slave"), profile: profile, whdload: whdload, kickstarts: nil)

    #expect(throws: BuilderError.self) { try run.prepare(in: directory) }
    #expect(!files.fileExists(atPath: directory.appendingPathComponent("Drive").path))
}
//---------------------------------------------------------------------------------------------------------------------------------//


