import Foundation

package struct DOSFiles: Decodable {
    let executable: String
    let requiresAGA: Bool

    package init(executable: String, requiresAGA: Bool) {
        self.executable = executable
        self.requiresAGA = requiresAGA
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


}

extension SlaveProject {
    func dosAssembly(_ loader: DOSFiles, name: String, copyright: String, info: String) throws -> String {
        guard (8192...2_097_152).contains(baseMemory) else {
            throw BuilderError.message("AmigaDOS base memory must be between 8 and 2048 KiB.")
        }
        guard expansionMemory <= UInt32(Int32.max) - 524_288 else {
            throw BuilderError.message("AmigaDOS expansion memory must leave room for the 512 KiB Kickstart image.")
        }

        let executable = loader.executable
        guard !executable.isEmpty, executable == executable.trimmingCharacters(in: .whitespaces),
              !executable.contains("/"), !executable.contains(":"), executable != ".", executable != ".." else {
            throw BuilderError.message("Enter the executable’s filename at the root of the data folder.")
        }
        let executableBytes = try stringData("SYS:" + executable, field: "executable")
        let agaOption = loader.requiresAGA ? "INITAGA         = 1\n" : ""
        let flags = loader.requiresAGA ? "WHDLF_ReqAGA" : "0"

        return """
                include "whdload.i"
                include "whdmacros.i"
                section SlaveCode,code

        CHIPMEMSIZE     = \(baseMemory)
        FASTMEMSIZE     = \(expansionMemory)    ; KickEmu adds 512 KiB for the ROM
        NUMDRIVES       = 0
        WPDRIVES        = 0
        HDINIT          = 1
        INIT_AUDIO      = 1
        INIT_MATHFFP    = 1
        BOOTDOS         = 1
        IOCACHE         = 1024
        \(agaOption)slv_Version     = 19
        slv_Flags       = \(flags)
        slv_keyexit     = $59                   ; F10

                include "whdload/kick31.s"

        slv_config      = slv_base              ; No custom options
        slv_CurrentDir:
                dc.b    "data",0
        slv_name:
        \(name)
        slv_copy:
        \(copyright)
        slv_info:
        \(info)
        ProgramName:
        \(executableBytes)
        ProgramArgs:
                dc.b    10,0                    ; Empty CLI arguments
                even

        _bootdos:
                moveq   #OLTAG_DOS,d0
                move.l  (4).w,a6
                jsr     (_LVOTaggedOpenLibrary,a6)
                tst.l   d0
                beq.s   .noDOS
                move.l  d0,a6

                lea     (ProgramName,pc),a0
                move.l  a0,d1
                jsr     (_LVOLoadSeg,a6)
                move.l  d0,d7
                beq.s   .loadError

                move.l  d7,d1
                move.l  #32768,d2                ; Command stack size
                lea     (ProgramArgs,pc),a0
                move.l  a0,d3
                moveq   #1,d4                    ; Include newline, exclude NUL
                jsr     (_LVORunCommand,a6)
                move.l  d0,d6

                move.l  d7,d1
                jsr     (_LVOUnLoadSeg,a6)
                tst.l   d6
                bmi.s   .runError
                pea     TDREASON_OK
                bra.s   .abort

        .loadError:
                jsr     (_LVOIoErr,a6)
                pea     (ProgramName,pc)
                move.l  d0,-(a7)
                pea     TDREASON_DOSREAD
                bra.s   .abort

        .noDOS:
                pea     (NoDOS,pc)
                bra.s   .fail

        .runError:
                pea     (RunError,pc)
        .fail:
                pea     TDREASON_FAILMSG
        .abort:
                move.l  (_resload,pc),a0
                jmp     (resload_Abort,a0)

        NoDOS:  dc.b    "Could not open dos.library",0
        RunError:
                dc.b    "Could not run the AmigaDOS executable",0
                even

        """
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


}
