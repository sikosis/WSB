import Foundation
import Testing
@testable import WSBCore

@Test func exportsSlaveWorkbenchIconAndData() throws {
    let files = FileManager.default
    let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let assets = directory.appendingPathComponent("data/assets")
    try files.createDirectory(at: assets, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: directory) }
    let slave = directory.appendingPathComponent("Game.slave")
    let slaveBytes = Data([0, 0, 3, 0xf3]) + Data("WHDLOADS".utf8)
    try slaveBytes.write(to: slave)
    try Data("123456789".utf8).write(to: assets.appendingPathComponent("level"))
    try Data([0]).write(to: assets.appendingPathComponent(".DS_Store"))

    let output = directory.appendingPathComponent("Game.lha")
    try Data([0xff]).write(to: output)
    try WHDLoadArchive.export(slave: slave, to: output)
    let archive = [UInt8](try Data(contentsOf: output))
    var offset = 0
    var entries: [String: Data] = [:]
    while archive[offset] != 0 {
        let headerSize = Int(archive[offset])
        let start = offset + 2
        let end = start + headerSize
        #expect(archive[offset + 1] == archive[start..<end].reduce(0, &+))
        #expect(String(decoding: archive[start..<(start + 5)], as: UTF8.self) == "-lh0-")
        let size = Int(archive[start + 5]) | (Int(archive[start + 6]) << 8)
        let name = String(decoding: archive[(start + 20)..<(end - 2)], as: UTF8.self)
        entries[name] = Data(archive[end..<(end + size)])
        if name == "Game/data/assets/level" {
            #expect(Array(archive[(end - 2)..<end]) == [0x3d, 0xbb])
        }
        offset = end + size
    }
    #expect(offset == archive.count - 1)
    #expect(entries["Game/Game.slave"] == slaveBytes)
    #expect(entries["Game/data/assets/level"] == Data("123456789".utf8))
    let icon = try #require(entries["Game/Game.info"])
    #expect(icon[48] == 4)
    #expect(icon.range(of: Data("WHDLoad\0".utf8)) != nil)
    #expect(icon.range(of: Data("SLAVE=Game.slave\0".utf8)) != nil)
    #expect(icon.range(of: Data("PRELOAD\0".utf8)) != nil)
    #expect(entries.count == 3)
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test func exportFailureKeepsExistingArchive() throws {
    let files = FileManager.default
    let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let data = directory.appendingPathComponent("data")
    try files.createDirectory(at: data, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: directory) }

    let output = directory.appendingPathComponent("Game.lha")
    let slave = directory.appendingPathComponent("Game.slave")
    let previous = Data([47])
    try previous.write(to: output)
    try (Data([0, 0, 3, 0xf3]) + Data("WHDLOADS".utf8)).write(to: slave)
    try files.createSymbolicLink(at: data.appendingPathComponent("link"), withDestinationURL: output)

    #expect(throws: BuilderError.self) { try WHDLoadArchive.export(slave: slave, to: output) }
    #expect(try Data(contentsOf: output) == previous)
}
//---------------------------------------------------------------------------------------------------------------------------------//


