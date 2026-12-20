import Foundation
import Darwin

package enum WHDLoadArchive {
    /// Writes a level-0 LHA install with a launch icon and the slave's sibling data folder.
    package static func export(slave: URL, to output: URL) throws {
        let files = FileManager.default
        let install = slave.deletingLastPathComponent()
        let name = slave.deletingPathExtension().lastPathComponent
        let dataDirectory = install.appendingPathComponent("data", isDirectory: true)
        let destination = output.resolvingSymlinksInPath().standardizedFileURL
        let resolvedData = dataDirectory.resolvingSymlinksInPath().standardizedFileURL
        guard destination != slave.resolvingSymlinksInPath().standardizedFileURL,
              !destination.path.hasPrefix(resolvedData.path + "/") else {
            throw BuilderError.message("Save the archive outside the data folder and at a different path from the slave.")
        }

        let slaveData = try Data(contentsOf: slave)
        guard slaveData.starts(with: [0, 0, 3, 0xf3]),
              let header = slaveData.range(of: Data("WHDLOADS".utf8)) else {
            throw BuilderError.message("The selected file is not a WHDLoad slave.")
        }
        let slaveFilename = name + ".slave"
        let projectIcon = WorkbenchIcon.project(
            slaveFilename: slaveFilename, original: try originalIcon(in: dataDirectory, matching: name)
        )

        let staging = output.deletingLastPathComponent().appendingPathComponent(".wsb-\(UUID())")
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: staging) }
        let temporary = staging.appendingPathComponent("archive.lha")
        try Data().write(to: temporary)
        let handle = try FileHandle(forWritingTo: temporary)
        defer { try? handle.close() }
        try write(slaveData, as: "\(name)/\(slaveFilename)", to: handle)
        try write(projectIcon, as: "\(name)/\(name).info", to: handle)
        try appendDataDirectory(dataDirectory, installName: name, to: handle)
        try handle.write(contentsOf: Data([0]))
        try handle.synchronize()
        try handle.close()

        if let database = THEA1200LaunchDatabase.containing(output.deletingLastPathComponent()) {
            try database.publish(archive: temporary, to: output, installName: name, slave: slaveData,
                                 headerEnd: header.upperBound)
        } else if rename(temporary.path, output.path) != 0 {
            let code = errno
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func appendDataDirectory(_ directory: URL, installName: String, to handle: FileHandle) throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]
        let root = try directory.resourceValues(forKeys: keys)
        guard root.isDirectory == true, root.isSymbolicLink != true else {
            throw BuilderError.message("The sibling data path must be a regular folder.")
        }
        var pending = [(directory, "")]
        var paths = Set<String>()
        while let (folder, prefix) = pending.popLast() {
            let children = try FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
            ).sorted { $0.lastPathComponent < $1.lastPathComponent }
            for child in children {
                let resource = try child.resourceValues(forKeys: keys)
                guard resource.isSymbolicLink != true else {
                    throw BuilderError.message("Replace the symbolic link \(child.lastPathComponent) in data with a regular file or folder.")
                }
                let relative = prefix + child.lastPathComponent
                guard paths.insert(relative.lowercased()).inserted else {
                    throw BuilderError.message("Two data items have the same Amiga filename: \(relative).")
                }
                if resource.isDirectory == true {
                    pending.append((child, relative + "/"))
                } else if resource.isRegularFile == true {
                    let bytes = try Data(contentsOf: child, options: .mappedIfSafe)
                    try write(bytes, as: "\(installName)/data/\(relative)", to: handle)
                }
            }
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func originalIcon(in directory: URL, matching name: String) throws -> Data? {
        guard FileManager.default.fileExists(atPath: directory.path) else { return nil }
        let root = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard root.isDirectory == true, root.isSymbolicLink != true else { return nil }
        let icons = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: .skipsHiddenFiles
        ).filter { url in
            guard url.pathExtension.lowercased() == "info",
                  (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return false }
            let companion = url.deletingPathExtension()
            let values = try? companion.resourceValues(forKeys: [.isRegularFileKey])
            return values?.isRegularFile == true
        }
        let icon = icons.first { $0.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(name) == .orderedSame }
            ?? (icons.count == 1 ? icons.first : nil)
        return try icon.map { try Data(contentsOf: $0) }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func write(_ data: Data, as path: String, to handle: FileHandle) throws {
        guard let filename = path.data(using: .isoLatin1),
              filename.count <= 233,
              filename.allSatisfy({ ((32...126).contains($0) || $0 >= 160) && $0 != 58 && $0 != 92 }) else {
            throw BuilderError.message("LHA paths must use printable Amiga characters and fit in 233 bytes: \(path).")
        }
        guard let size = UInt32(exactly: data.count) else {
            throw BuilderError.message("This LHA format supports files smaller than 4 GiB: \(path).")
        }
        var header = Data("-lh0-".utf8)
        for value in [size, size, 0x0021_0000] {
            withUnsafeBytes(of: value.littleEndian) { header.append(contentsOf: $0) }
        }
        header.append(contentsOf: [0x20, 0, UInt8(filename.count)])
        header.append(filename)
        var crc: UInt16 = 0
        for byte in data {
            crc = (crc >> 8) ^ crcTable[Int((crc ^ UInt16(byte)) & 0xff)]
        }
        withUnsafeBytes(of: crc.littleEndian) { header.append(contentsOf: $0) }
        try handle.write(contentsOf: Data([UInt8(header.count), header.reduce(0, &+)]))
        try handle.write(contentsOf: header)
        try handle.write(contentsOf: data)
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static let crcTable: [UInt16] = (0...255).map { index in
        (0..<8).reduce(UInt16(index)) { value, _ in
            (value >> 1) ^ (value & 1 == 0 ? 0 : 0xa001)
        }
    }
}

private enum WorkbenchIcon {
    static func project(slaveFilename: String, original: Data?) -> Data {
        var icon = original.flatMap(classicToolImage) ?? genericImage()
        icon[48] = 4
        icon.replaceSubrange(50..<58, with: [0, 0, 0, 1, 0, 0, 0, 1])
        appendString("WHDLoad", to: &icon)
        appendLong(12, to: &icon) // Two tool type pointers plus a terminator.
        appendString("SLAVE=\(slaveFilename)", to: &icon)
        appendString("PRELOAD", to: &icon)
        return icon
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func classicToolImage(_ icon: Data) -> Data? {
        // Preserve the original art when the DiskObject consists of a single classic planar image.
        guard icon.count >= 98, icon.prefix(4) == Data([0xe3, 0x10, 0, 1]), icon[48] == 3,
              icon[50..<58].allSatisfy({ $0 == 0 }), icon[26..<30].allSatisfy({ $0 == 0 }) else {
            return nil
        }
        let width = Int(icon[82]) * 256 + Int(icon[83])
        let height = Int(icon[84]) * 256 + Int(icon[85])
        let depth = Int(icon[86]) * 256 + Int(icon[87])
        guard width > 0, height > 0, (1...8).contains(depth),
              icon.count == 98 + ((width + 15) / 16) * 2 * height * depth else {
            return nil
        }
        return icon
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func genericImage() -> Data {
        // A classic 16x16 monochrome floppy icon.
        var icon = Data(repeating: 0, count: 98)
        icon.replaceSubrange(0..<4, with: [0xe3, 0x10, 0, 1])
        icon.replaceSubrange(12..<26, with: [0, 16, 0, 16, 0, 4, 0, 1, 0, 1, 0, 0, 0, 1])
        icon.replaceSubrange(58..<66, with: [0x80, 0, 0, 0, 0x80, 0, 0, 0])
        icon[76] = 0x10
        icon.replaceSubrange(82..<94, with: [0, 16, 0, 16, 0, 1, 0, 0, 0, 1, 1, 0])
        let rows: [UInt16] = [
            0x7ffc, 0x4a16, 0x4a13, 0x4a11, 0x4ff1, 0x4001, 0x5ffd, 0x5005,
            0x57e5, 0x5005, 0x57e5, 0x5005, 0x5005, 0x5ffd, 0x4001, 0x7fff
        ]
        for row in rows {
            icon.append(UInt8(row >> 8))
            icon.append(UInt8(row & 0xff))
        }
        return icon
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func appendString(_ value: String, to icon: inout Data) {
        let bytes = value.data(using: .isoLatin1) ?? Data()
        appendLong(UInt32(bytes.count + 1), to: &icon)
        icon.append(bytes)
        icon.append(0)
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func appendLong(_ value: UInt32, to icon: inout Data) {
        withUnsafeBytes(of: value.bigEndian) { icon.append(contentsOf: $0) }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


}
