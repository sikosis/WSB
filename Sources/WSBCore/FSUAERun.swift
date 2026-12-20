import Foundation

/// Runs an assembled slave on a disposable boot volume with the selected FS-UAE machine settings.
package struct FSUAERun: Sendable {
    package let slave: URL
    package let profile: URL
    package let whdload: URL
    package let kickstarts: URL?

    package init(slave: URL, profile: URL, whdload: URL, kickstarts: URL?) {
        self.slave = slave
        self.profile = profile
        self.whdload = whdload
        self.kickstarts = kickstarts
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static let kickstartNames = ["kick40068.A1200", "kick40068.A4000", "kick40063.A600"]

    package static func hasKickstartPair(in directory: URL) -> Bool {
        kickstartNames.contains { name in
            [name, name + ".RTB"].allSatisfy {
                FileManager.default.isReadableFile(atPath: directory.appendingPathComponent($0).path)
            }
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    /// Stages the boot volume and emulator configuration under an existing private directory.
    package func prepare(in scratch: URL) throws -> URL {
        let files = FileManager.default
        guard files.isReadableFile(atPath: whdload.path) else {
            throw BuilderError.message("The WHDLoad developer package must contain C/WHDLoad to run a slave.")
        }
        let config = try configuration(in: scratch)
        let drive = scratch.appendingPathComponent("Drive")
        let commands = drive.appendingPathComponent("C")
        let startup = drive.appendingPathComponent("S")
        let game = drive.appendingPathComponent("Game")
        let roms = drive.appendingPathComponent("Devs/Kickstarts")
        for directory in [commands, startup, game, roms] {
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
        }

        try files.copyItem(at: whdload.resolvingSymlinksInPath(), to: commands.appendingPathComponent("WHDLoad"))
        try files.copyItem(at: slave.resolvingSymlinksInPath(), to: game.appendingPathComponent("Test.slave"))
        let assets = slave.deletingLastPathComponent().appendingPathComponent("data")
        var isDirectory: ObjCBool = false
        if files.fileExists(atPath: assets.path, isDirectory: &isDirectory), isDirectory.boolValue {
            let copy = game.appendingPathComponent("data")
            try files.copyItem(at: assets.resolvingSymlinksInPath(), to: copy)
            let children = files.enumerator(at: copy, includingPropertiesForKeys: [.isSymbolicLinkKey])
            while let child = children?.nextObject() as? URL {
                if try child.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
                    throw BuilderError.message("Use a regular file or folder instead of the symbolic link at \(child.lastPathComponent) in data.")
                }
            }
        }

        if let kickstarts {
            for name in Self.kickstartNames {
                let image = kickstarts.appendingPathComponent(name)
                let rtb = kickstarts.appendingPathComponent(name + ".RTB")
                if files.isReadableFile(atPath: image.path), files.isReadableFile(atPath: rtb.path) {
                    for file in [image, rtb] {
                        try files.copyItem(at: file.resolvingSymlinksInPath(), to: roms.appendingPathComponent(file.lastPathComponent))
                    }
                }
            }
        }

        let boot = "CD SYS:Game\nC:WHDLoad Test.slave PRELOAD SPLASHDELAY=0\n"
        try Data(boot.utf8).write(to: startup.appendingPathComponent("startup-sequence"))
        let destination = scratch.appendingPathComponent("WSB-Test.fs-uae")
        try Data(config.utf8).write(to: destination)
        return destination
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func configuration(in scratch: URL) throws -> String {
        let text = try String(contentsOf: profile, encoding: .utf8)
        let allowed: Set<String> = [
            "amiga_model", "cpu", "fpu", "mmu", "jit_compiler",
            "chip_memory", "fast_memory", "slow_memory", "zorro_iii_memory",
            "kickstart_file", "kickstart_ext_file", "ntsc_mode", "accuracy",
            "joystick_port_0", "joystick_port_0_mode", "joystick_port_1", "joystick_port_1_mode"
        ]
        var settings: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
            if allowed.contains(key) {
                settings[key] = parts[1].trimmingCharacters(in: .whitespaces)
            }
        }
        guard let model = settings["amiga_model"], !model.isEmpty else {
            throw BuilderError.message("The FS-UAE profile needs an amiga_model setting.")
        }
        for key in ["kickstart_file", "kickstart_ext_file"] {
            if let path = settings[key], !path.isEmpty {
                settings[key] = try romPath(path)
            }
        }

        if ["none", "nothing"].contains(settings["joystick_port_1"]?.lowercased() ?? "")
            || settings["joystick_port_1_mode"]?.lowercased() == "nothing" {
            settings["joystick_port_1"] = "keyboard"
            settings["joystick_port_1_mode"] = "joystick"
            settings["keyboard_key_space"] = "action_joy_1_fire_button"
        }

        settings["base_dir"] = scratch.path
        settings["hard_drive_0"] = scratch.appendingPathComponent("Drive").path
        settings["hard_drive_0_label"] = "WSBTest"
        settings["floppy_drive_count"] = "0"
        settings["automatic_input_grab"] = "0"
        settings["end_config"] = "1"
        return "[fs-uae]\n" + settings.keys.sorted().map { "\($0) = \(settings[$0, default: ""])" }.joined(separator: "\n") + "\n"
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func romPath(_ path: String) throws -> String {
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser.path
        let expanded = (path.replacingOccurrences(of: "$HOME/", with: home + "/") as NSString).expandingTildeInPath
        if expanded.hasPrefix("/"), files.isReadableFile(atPath: expanded) {
            return expanded
        }
        if !expanded.hasPrefix("/") {
            let configurationDirectory = profile.deletingLastPathComponent()
            let kickstartDirectory = configurationDirectory.deletingLastPathComponent().appendingPathComponent("Kickstarts")
            for directory in [configurationDirectory, kickstartDirectory] {
                let candidate = directory.appendingPathComponent(expanded).standardizedFileURL.path
                if files.isReadableFile(atPath: candidate) {
                    return candidate
                }
            }
        }
        throw BuilderError.message("Cannot read the host ROM from the FS-UAE profile at \(path).")
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


}
