import Foundation

package struct Assembler {
    /// Assembles a source file and only replaces the destination after vasm succeeds.
    package static func build(
        source: URL, output: URL, executable: URL, includes: URL, ndk: URL, captureDiagnostics: Bool = false
    ) throws {
        let files = FileManager.default
        guard files.isExecutableFile(atPath: executable.path) else {
            throw BuilderError.message("vasm is missing or is not executable at \(executable.path).")
        }
        guard files.isReadableFile(atPath: source.path) else {
            throw BuilderError.message("Cannot read the assembly source at \(source.path).")
        }
        guard files.isReadableFile(atPath: includes.appendingPathComponent("whdload.i").path) else {
            throw BuilderError.message("Cannot read whdload.i in \(includes.path).")
        }
        guard files.isReadableFile(atPath: ndk.appendingPathComponent("exec/types.i").path) else {
            throw BuilderError.message("Cannot read exec/types.i in the Amiga NDK include directory at \(ndk.path).")
        }
        guard source.resolvingSymlinksInPath() != output.resolvingSymlinksInPath() else {
            throw BuilderError.message("The output path must differ from the assembly source path.")
        }

        let directory = output.deletingLastPathComponent().appendingPathComponent(".wsb-\(UUID())")
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: directory) }
        let temporaryOutput = directory.appendingPathComponent("output.slave")

        let kickSources = includes.deletingLastPathComponent().appendingPathComponent("Src/sources")
        let aliases = directory.appendingPathComponent("lvo")
        for library in ["dos", "exec", "graphics", "expansion"] {
            let oldName = "lvo/\(library).i"
            let newName = "lvo/\(library)_lib.i"
            if !files.isReadableFile(atPath: ndk.appendingPathComponent(oldName).path),
               files.isReadableFile(atPath: ndk.appendingPathComponent(newName).path) {
                // KickEmu uses the older vector include names.
                try files.createDirectory(at: aliases, withIntermediateDirectories: true)
                try Data("        include \"\(newName)\"\n".utf8).write(
                    to: directory.appendingPathComponent(oldName)
                )
            }
        }

        let process = Process()
        process.executableURL = executable
        process.currentDirectoryURL = source.deletingLastPathComponent()
        process.arguments = [
            "-m68000", "-Fhunkexe", "-nosym", "-I\(includes.path)", "-I\(ndk.path)",
            "-I\(kickSources.path)", "-I\(directory.path)",
            "-o", temporaryOutput.path, source.path
        ]
        let diagnostics = directory.appendingPathComponent("vasm.log")
        let log: FileHandle?
        if captureDiagnostics {
            try Data().write(to: diagnostics)
            log = try FileHandle(forWritingTo: diagnostics)
            process.standardOutput = log
            process.standardError = log
        } else {
            log = nil
        }
        defer { try? log?.close() }

        try process.run()
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            let summary = "vasm failed (status \(process.terminationStatus))."
            if captureDiagnostics, let log = try? String(contentsOf: diagnostics, encoding: .utf8) {
                throw BuilderError.message(summary + "\n\n" + log.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            throw BuilderError.message(summary)
        }

        let data = try Data(contentsOf: temporaryOutput)
        guard data.starts(with: [0x00, 0x00, 0x03, 0xf3]) else {
            throw BuilderError.message("vasm did not produce an Amiga Hunk executable.")
        }
        try data.write(to: output, options: .atomic)
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


}
