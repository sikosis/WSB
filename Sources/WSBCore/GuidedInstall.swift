import Foundation

/// Creates a self-contained AmigaDOS install from a prebuilt Amiga executable.
package struct GuidedInstall: Sendable {
    package let executable: URL
    package let assets: [URL]
    package let project: SlaveProject

    package init(executable: URL, assets: [URL], project: SlaveProject) {
        self.executable = executable
        self.assets = assets
        self.project = project
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    package static func validateExecutable(_ url: URL) throws {
        let file = url.resolvingSymlinksInPath()
        guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw BuilderError.message("Choose a compiled Amiga executable.")
        }
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        guard try input.read(upToCount: 4) == Data([0, 0, 0x03, 0xf3]) else {
            throw BuilderError.message("Choose a compiled Amiga Hunk executable.")
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    package func build(
        in destination: URL, assembler: URL, includes: URL, ndk: URL
    ) throws -> (source: URL, slave: URL) {
        let files = FileManager.default
        try Self.validateExecutable(executable)
        let assembly = try project.assembly()
        guard !files.fileExists(atPath: destination.path) else {
            throw BuilderError.message("Choose a new install folder. A folder or file already exists at that location.")
        }
        let containingFolder = executable.deletingLastPathComponent()
        let copyDataFolder = containingFolder.lastPathComponent.caseInsensitiveCompare("data") == .orderedSame
        let parent = destination.deletingLastPathComponent()
        let destinationParent = parent.resolvingSymlinksInPath().standardizedFileURL.path.lowercased()
        let sources = copyDataFolder ? [containingFolder] + assets : assets
        for source in sources {
            let path = source.resolvingSymlinksInPath().standardizedFileURL.path.lowercased()
            guard path != destinationParent, !destinationParent.hasPrefix(path.hasSuffix("/") ? path : path + "/") else {
                throw BuilderError.message("Choose an install location outside the selected data folders.")
            }
        }

        let stage = parent.appendingPathComponent(".wsb-install-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: stage) }

        let data = stage.appendingPathComponent("data", isDirectory: true)
        if copyDataFolder {
            try files.copyItem(at: containingFolder.resolvingSymlinksInPath(), to: data)
        } else {
            try files.createDirectory(at: data, withIntermediateDirectories: false)
            try files.copyItem(at: executable.resolvingSymlinksInPath(),
                               to: data.appendingPathComponent(executable.lastPathComponent))
        }
        var names = Set(try files.contentsOfDirectory(atPath: data.path).map { $0.lowercased() })
        for asset in assets {
            guard names.insert(asset.lastPathComponent.lowercased()).inserted else {
                throw BuilderError.message("More than one selected item uses the name \(asset.lastPathComponent).")
            }
            try files.copyItem(at: asset.resolvingSymlinksInPath(),
                               to: data.appendingPathComponent(asset.lastPathComponent))
        }

        // FS-UAE stages a copy of this tree. Reject links before publishing an unusable install.
        let children = files.enumerator(at: data, includingPropertiesForKeys: [.isSymbolicLinkKey])
        while let child = children?.nextObject() as? URL {
            if try child.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
                throw BuilderError.message("Use a regular file or folder instead of the symbolic link at \(child.lastPathComponent) in data.")
            }
        }

        let stem = executable.deletingPathExtension().lastPathComponent
        let source = stage.appendingPathComponent(stem).appendingPathExtension("s")
        let slave = stage.appendingPathComponent(stem).appendingPathExtension("slave")
        try Data(assembly.utf8).write(to: source, options: .atomic)
        try Assembler.build(source: source, output: slave, executable: assembler,
                            includes: includes, ndk: ndk, captureDiagnostics: true)
        try files.moveItem(at: stage, to: destination)
        return (destination.appendingPathComponent(source.lastPathComponent),
                destination.appendingPathComponent(slave.lastPathComponent))
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


}
