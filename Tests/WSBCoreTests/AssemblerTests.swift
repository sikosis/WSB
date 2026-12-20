import Foundation
import Testing
@testable import WSBCore

@Test func capturesAssemblerDiagnosticsAndKeepsPreviousOutput() throws {
    let files = FileManager.default
    let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let execIncludes = directory.appendingPathComponent("exec")
    try files.createDirectory(at: execIncludes, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: directory) }

    let assembler = directory.appendingPathComponent("vasm")
    let source = directory.appendingPathComponent("Blank.s")
    let output = directory.appendingPathComponent("Blank.slave")
    let previous = Data([0, 0, 3, 0xf3, 0x12, 0x34])
    try Data().write(to: source)
    try Data().write(to: directory.appendingPathComponent("whdload.i"))
    try Data().write(to: execIncludes.appendingPathComponent("types.i"))
    try previous.write(to: output)
    try Data("""
        #!/bin/sh
        echo 'assembly stopped' >&2
        exit 7

        """.utf8).write(to: assembler)
    try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: assembler.path)

    do {
        try Assembler.build(
            source: source, output: output, executable: assembler,
            includes: directory, ndk: directory, captureDiagnostics: true
        )
        Issue.record("Expected vasm to fail")
    } catch let error as BuilderError {
        #expect(error.localizedDescription.contains("status 7"))
        #expect(error.localizedDescription.contains("assembly stopped"))
    }
    #expect(try Data(contentsOf: output) == previous)
}
//---------------------------------------------------------------------------------------------------------------------------------//


