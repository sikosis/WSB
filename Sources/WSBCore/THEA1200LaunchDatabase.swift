import CryptoKit
import Darwin
import Foundation

struct THEA1200LaunchDatabase {
    let url: URL

    private static let exportLock = NSLock()
    private static let path = "THEA1200/whdboot/game-data/whdload_db.xml"

    static func containing(_ directory: URL) -> Self? {
        let files = FileManager.default
        var folder = directory.resolvingSymlinksInPath().standardizedFileURL
        for _ in folder.pathComponents {
            let database = folder.appendingPathComponent(path)
            if files.fileExists(atPath: database.path) {
                return Self(url: database)
            }
            folder.deleteLastPathComponent()
        }
        return nil
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    func publish(archive: URL, to output: URL, installName: String, slave: Data, headerEnd: Int) throws {
        Self.exportLock.lock()
        defer { Self.exportLock.unlock() }

        let original = try Data(contentsOf: url)
        let updated = try update(original, archive: archive, filename: output.deletingPathExtension().lastPathComponent,
                                 installName: installName, slave: slave, headerEnd: headerEnd)
        let files = FileManager.default
        let backup = archive.deletingLastPathComponent().appendingPathComponent("previous.lha")
        let hadArchive = files.fileExists(atPath: output.path)
        if hadArchive {
            try files.copyItem(at: output, to: backup)
        }
        try Self.replace(archive, withDestination: output)
        do {
            guard try Data(contentsOf: url) == original else {
                throw BuilderError.message("The THEA1200 launch database changed during export. Try again.")
            }
            if updated != original {
                try updated.write(to: url, options: .atomic)
            }
        } catch {
            let databaseError = error
            do {
                if hadArchive {
                    try Self.replace(backup, withDestination: output)
                } else {
                    try files.removeItem(at: output)
                }
            } catch {
                throw BuilderError.message("The THEA1200 launch entry could not be saved and the archive could not be restored. \(databaseError.localizedDescription) \(error.localizedDescription)")
            }
            throw BuilderError.message("Could not save the THEA1200 launch entry. \(databaseError.localizedDescription)")
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func replace(_ source: URL, withDestination destination: URL) throws {
        guard rename(source.path, destination.path) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func update(
        _ original: Data, archive: URL, filename: String, installName: String, slave: Data, headerEnd: Int
    ) throws -> Data {
        let document: XMLDocument
        do {
            document = try XMLDocument(data: original, options: [.nodePreserveAll, .nodeLoadExternalEntitiesNever])
        } catch {
            throw BuilderError.message("The THEA1200 launch database is not valid XML.")
        }
        guard let root = document.rootElement(), root.name == "whdbooter" else {
            throw BuilderError.message("The THEA1200 launch database needs a whdbooter root element.")
        }

        // The launcher identifies an archive by its SHA-1 checksum.
        let bytes = try Data(contentsOf: archive, options: .mappedIfSafe)
        let checksum = Insecure.SHA1.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let matches = root.elements(forName: "game").filter { entry in
            entry.attribute(forName: "filename")?.stringValue?.caseInsensitiveCompare(filename) == .orderedSame
        }
        guard matches.count <= 1 else {
            throw BuilderError.message("The THEA1200 launch database already has several entries named \(filename). Export under a different filename.")
        }

        let entry = matches.first ?? XMLElement(name: "game")
        let unchanged = entry.attribute(forName: "filename")?.stringValue == filename
            && entry.attribute(forName: "sha1")?.stringValue == checksum
        if unchanged { return original }
        entry.removeAttribute(forName: "filename")
        entry.addAttribute(Self.attribute("filename", value: filename))
        entry.removeAttribute(forName: "sha1")
        entry.addAttribute(Self.attribute("sha1", value: checksum))
        if entry.elements(forName: "name").isEmpty {
            entry.addChild(XMLElement(name: "name", stringValue: installName))
        }
        let slaveName = installName + ".slave"
        let slaveEntry = entry.elements(forName: "slave").first { $0.elements(forName: "filename").first?.stringValue == slaveName }
            ?? XMLElement(name: "slave")
        slaveEntry.detach()
        slaveEntry.removeAttribute(forName: "number")
        slaveEntry.addAttribute(Self.attribute("number", value: "1"))
        for name in ["subpath", "slave_count", "slave_default", "slave"] {
            entry.elements(forName: name).forEach { $0.detach() }
        }
        for (key, value) in [("subpath", installName), ("slave_count", "1"), ("slave_default", slaveName)] {
            entry.addChild(XMLElement(name: key, stringValue: value))
        }
        if entry.elements(forName: "slave_libraries").isEmpty {
            entry.addChild(XMLElement(name: "slave_libraries", stringValue: "False"))
        }
        slaveEntry.elements(forName: "filename").forEach { $0.detach() }
        slaveEntry.addChild(XMLElement(name: "filename", stringValue: slaveName))
        slaveEntry.elements(forName: "datapath").forEach { $0.detach() }
        if let dataPath = Self.dataPath(in: slave, headerEnd: headerEnd) {
            slaveEntry.addChild(XMLElement(name: "datapath", stringValue: dataPath))
        }
        entry.addChild(slaveEntry)
        if entry.elements(forName: "hardware").isEmpty {
            entry.addChild(XMLElement(name: "hardware", stringValue: "\nPRIMARY_CONTROL=JOYSTICK\nPORT1=JOY\nCHIPSET=AGA\nCPU=68020\nFAST_RAM=8\n"))
        }
        if matches.isEmpty {
            root.addChild(entry)
        }
        return document.xmlData(options: [.nodePreserveAll])
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func attribute(_ name: String, value: String) -> XMLNode {
        let attribute = XMLNode(kind: .attribute)
        attribute.name = name
        attribute.stringValue = value
        return attribute
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private static func dataPath(in slave: Data, headerEnd: Int) -> String? {
        // ws_CurrentDir is a big-endian word at offset 26 from the four-byte security stub.
        let field = headerEnd + 14
        guard headerEnd >= 12, field + 1 < slave.count else { return nil }
        let offset = Int(slave[field]) << 8 | Int(slave[field + 1])
        let start = headerEnd - 12 + offset
        guard offset != 0, start < slave.count,
              let end = slave[start...].firstIndex(of: 0), end > start else { return nil }
        return String(data: slave[start..<end], encoding: .isoLatin1)
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


}
