import Foundation
import Testing
@testable import WSBCore

@Test func generatesAmigaDOSBootstrap() throws {
    let data = Data("""
        {
          "name": "Example Game", "copyright": "©2026 Author", "info": "",
          "baseMemory": 2097152, "expansionMemory": 2097152,
          "dosFiles": { "executable": "Game", "requiresAGA": true }
        }
        """.utf8)
    let source = try JSONDecoder().decode(SlaveProject.self, from: data).assembly()
    #expect(source.contains("include \"whdload/kick31.s\""))
    #expect(source.contains("dc.b    \"data\",0"))
    #expect(source.contains("83,89,83,58,71,97,109,101,0"))
    #expect(source.contains("INITAGA         = 1"))
    #expect(source.contains("slv_Flags       = WHDLF_ReqAGA"))
    #expect(source.contains("slv_copy:\n        dc.b    50,48,50,54,32,65,117,116,104,111,114,0"))
    #expect(source.contains("slv_keyexit     = $59"))
    #expect(source.contains("(_LVOLoadSeg,a6)"))
    #expect(source.contains("(_LVORunCommand,a6)"))
    #expect(source.contains("(_LVOUnLoadSeg,a6)"))
    #expect(source.contains("TDREASON_DOSREAD"))
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test(arguments: ["", "SYS:Game", "data/Game", "..", "Game\n"])
func rejectsInvalidDOSExecutable(_ executable: String) {
    let project = SlaveProject(
        name: "Example", copyright: "", info: "", baseMemory: 524_288, expansionMemory: 0,
        dosFiles: DOSFiles(executable: executable, requiresAGA: false)
    )
    #expect(throws: BuilderError.self) { try project.assembly() }
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test(arguments: [4096, 2_101_248] as [UInt32])
func rejectsChipMemoryOutsideKickEmuRange(_ baseMemory: UInt32) {
    let project = SlaveProject(
        name: "Example", copyright: "", info: "", baseMemory: baseMemory, expansionMemory: 0,
        dosFiles: DOSFiles(executable: "Game", requiresAGA: false)
    )
    #expect(throws: BuilderError.self) { try project.assembly() }
}
//---------------------------------------------------------------------------------------------------------------------------------//


@Test func reservesExpansionMemoryForKickstart() {
    let project = SlaveProject(
        name: "Example", copyright: "", info: "", baseMemory: 524_288, expansionMemory: 0x7fff_f000,
        dosFiles: DOSFiles(executable: "Game", requiresAGA: false)
    )
    #expect(throws: BuilderError.self) { try project.assembly() }
}
//---------------------------------------------------------------------------------------------------------------------------------//


