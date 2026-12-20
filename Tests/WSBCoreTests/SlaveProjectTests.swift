import Foundation
import Testing
@testable import WSBCore

@Test func generatesWHDLoad17HeaderAndAbortEntry() throws {
    let project = SlaveProject(
        name: "Example", copyright: "", info: "Line 1\nLine 2",
        baseMemory: 524_288, expansionMemory: 4096
    )
    let assembly = try project.assembly()
    #expect(assembly.contains("SLAVE_HEADER"))
    #expect(assembly.contains("Start-SlaveHeader"))
    #expect(assembly.contains("dc.l    524288"))
    #expect(assembly.contains("76,105,110,101,32,49,10,76,105,110,101,32,50,0"))
    #expect(assembly.contains("move.l  #TDREASON_OK,-(a7)"))
    #expect(assembly.contains("jmp     (resload_Abort,a0)"))
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test func encodesAssemblerMetacharactersAsData() throws {
    let project = SlaveProject(
        name: "A\";\\B", copyright: "", info: "",
        baseMemory: 4096, expansionMemory: 0
    )
    let assembly = try project.assembly()
    #expect(assembly.contains("65,34,59,92,66,0"))
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test(arguments: ["", "🎮", "Line\nBreak", String(repeating: "A", count: 256)])
func rejectsInvalidName(_ name: String) {
    let project = SlaveProject(name: name, copyright: "", info: "", baseMemory: 4096, expansionMemory: 0)
    #expect(throws: BuilderError.self) { try project.assembly() }
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test(arguments: [0, 4, 4097] as [UInt32])
func rejectsInvalidBaseMemory(_ memory: UInt32) {
    let project = SlaveProject(name: "Example", copyright: "", info: "", baseMemory: memory, expansionMemory: 0)
    #expect(throws: BuilderError.self) { try project.assembly() }
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test(arguments: [4, 0x8000_0000] as [UInt32])
func rejectsInvalidExpansionMemory(_ memory: UInt32) {
    let project = SlaveProject(name: "Example", copyright: "", info: "", baseMemory: 4096, expansionMemory: memory)
    #expect(throws: BuilderError.self) { try project.assembly() }
}
//---------------------------------------------------------------------------------------------------------------------------------//



@Test func encodesAmigaLatin1Metadata() throws {
    let project = SlaveProject(
        name: "Café", copyright: "2026 Author", info: "© Café",
        baseMemory: 4096, expansionMemory: 0
    )
    let assembly = try project.assembly()
    #expect(assembly.contains("67,97,102,233,0"))
    #expect(assembly.contains("169,32,67,97,102,233,0"))
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test(arguments: ["©2026 Author", "© 2026 Author", "  © 2026 Author", "2026 Author"])
func storesCopyrightWithoutTheDisplayPrefix(_ copyright: String) throws {
    let project = SlaveProject(
        name: "Example Game", copyright: copyright, info: "",
        baseMemory: 4096, expansionMemory: 0
    )
    let assembly = try project.assembly()
    #expect(assembly.contains("SlaveCopyright:\n        dc.b    50,48,50,54,32,65,117,116,104,111,114,0"))
}
//---------------------------------------------------------------------------------------------------------------------------------//


