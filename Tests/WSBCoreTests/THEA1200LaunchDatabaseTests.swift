import CryptoKit
import Darwin
import Foundation
import Testing
@testable import WSBCore

@Test func usbExportRegistersRenamedArchiveAndRefreshesItsChecksum() throws {
    let fixture = try THEA1200ExportFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    try """
        <?xml version="1.0" encoding="UTF-8"?>
        <whdbooter timestamp="original">
          <!-- Preserved -->
          <game filename="Other"><name>Other Game</name></game>
        </whdbooter>
        """.write(to: fixture.database, atomically: true, encoding: .utf8)

    try WHDLoadArchive.export(slave: fixture.slave, to: fixture.archive)
    let first = try XMLDocument(contentsOf: fixture.database)
    let root = try #require(first.rootElement())
    let games = root.elements(forName: "game")
    try #require(games.count == 2)
    #expect(root.attribute(forName: "timestamp")?.stringValue == "original")
    #expect(games[0].elements(forName: "name").first?.stringValue == "Other Game")

    let game = games[1]
    #expect(game.attribute(forName: "filename")?.stringValue == "Export & Test")
    #expect(game.elements(forName: "subpath").first?.stringValue == "Game")
    #expect(game.elements(forName: "slave_default").first?.stringValue == "Game.slave")
    #expect(game.elements(forName: "slave").first?.elements(forName: "datapath").first?.stringValue == "data")
    let firstChecksum = try archiveChecksum(fixture.archive)
    #expect(game.attribute(forName: "sha1")?.stringValue == firstChecksum)
    let hardware = try #require(game.elements(forName: "hardware").first)
    #expect(hardware.stringValue?.contains("FAST_RAM=8") == true)

    hardware.stringValue = "\nCHIPSET=AGA\nFAST_RAM=4\n"
    try first.xmlData.write(to: fixture.database)
    try Data([99]).write(to: fixture.asset)
    try WHDLoadArchive.export(slave: fixture.slave, to: fixture.archive)

    let refreshedRoot = try #require(XMLDocument(contentsOf: fixture.database).rootElement())
    let refreshedGames = refreshedRoot.elements(forName: "game")
    try #require(refreshedGames.count == 2)
    let updatedChecksum = try archiveChecksum(fixture.archive)
    #expect(updatedChecksum != firstChecksum)
    #expect(refreshedGames[1].attribute(forName: "sha1")?.stringValue == updatedChecksum)
    #expect(refreshedGames[1].elements(forName: "hardware").first?.stringValue == "\nCHIPSET=AGA\nFAST_RAM=4\n")
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test func invalidUSBDatabaseLeavesPreviousArchiveIntact() throws {
    let fixture = try THEA1200ExportFixture()
    defer { try? FileManager.default.removeItem(at: fixture.directory) }
    let invalid = Data("<invalid".utf8)
    let previous = Data([47])
    try invalid.write(to: fixture.database)
    try previous.write(to: fixture.archive)

    #expect(throws: BuilderError.self) {
        try WHDLoadArchive.export(slave: fixture.slave, to: fixture.archive)
    }
    #expect(try Data(contentsOf: fixture.archive) == previous)
    #expect(try Data(contentsOf: fixture.database) == invalid)
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test(.enabled(if: getuid() != 0), arguments: [false, true])
func usbDatabaseWriteFailureRollsBackArchive(_ hadArchive: Bool) throws {
    let fixture = try THEA1200ExportFixture()
    let files = FileManager.default
    let parent = fixture.database.deletingLastPathComponent()
    defer {
        try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: parent.path)
        try? files.removeItem(at: fixture.directory)
    }
    let original = Data("<whdbooter/>".utf8)
    let previous = Data([47])
    try original.write(to: fixture.database)
    if hadArchive {
        try previous.write(to: fixture.archive)
    }
    try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: parent.path)

    #expect(throws: BuilderError.self) {
        try WHDLoadArchive.export(slave: fixture.slave, to: fixture.archive)
    }
    #expect(try Data(contentsOf: fixture.database) == original)
    if hadArchive {
        #expect(try Data(contentsOf: fixture.archive) == previous)
    } else {
        #expect(!files.fileExists(atPath: fixture.archive.path))
    }
}
//---------------------------------------------------------------------------------------------------------------------------------//


private struct THEA1200ExportFixture {
    let directory: URL
    let database: URL
    let archive: URL
    let slave: URL
    let asset: URL

    init() throws {
        let files = FileManager.default
        directory = files.temporaryDirectory.appendingPathComponent("WSB-USB-\(UUID())")
        let usb = directory.appendingPathComponent("USB")
        database = usb.appendingPathComponent("THEA1200/whdboot/game-data/whdload_db.xml")
        archive = usb.appendingPathComponent("Games/A-E/Export & Test.lha")
        slave = directory.appendingPathComponent("Install/Game.slave")
        asset = directory.appendingPathComponent("Install/data/Game")
        for file in [database, archive, asset] {
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        var header = Data([0x70, 0xff, 0x4e, 0x75]) + Data("WHDLOADS".utf8)
        header += Data(repeating: 0, count: 14)
        header += Data([0, 28]) + Data("data\0".utf8)
        try (Data([0, 0, 3, 0xf3]) + header).write(to: slave)
        try Data([7]).write(to: asset)
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


}

private func archiveChecksum(_ url: URL) throws -> String {
    try Insecure.SHA1.hash(data: Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
}
//---------------------------------------------------------------------------------------------------------------------------------//


