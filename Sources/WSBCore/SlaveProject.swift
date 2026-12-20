import Foundation

package struct SlaveProject: Decodable {
    let name: String
    let copyright: String
    let info: String
    let baseMemory: UInt32
    let expansionMemory: UInt32
    let dosFiles: DOSFiles?

    package init(name: String, copyright: String, info: String, baseMemory: UInt32, expansionMemory: UInt32,
                 dosFiles: DOSFiles? = nil) {
        self.name = name
        self.copyright = copyright
        self.info = info
        self.baseMemory = baseMemory
        self.expansionMemory = expansionMemory
        self.dosFiles = dosFiles
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    /// Generates editable assembly for the selected WHDLoad template.
    package func assembly() throws -> String {
        guard !name.isEmpty else {
            throw BuilderError.message("The slave name must contain at least one character.")
        }
        guard baseMemory > 0, baseMemory.isMultiple(of: 4096),
              expansionMemory <= Int32.max, expansionMemory.isMultiple(of: 4096) else {
            throw BuilderError.message("Memory sizes must be multiples of 4096 bytes, with nonzero base memory and expansion memory below 2 GiB.")
        }

        let nameBytes = try stringData(name, field: "name")
        // WHDLoad adds the copyright symbol when it displays this header field.
        let copyrightText = copyright.drop(while: { $0 == " " })
        let storedCopyright = copyrightText.first == "©"
            ? String(copyrightText.dropFirst().drop(while: { $0 == " " }))
            : copyright
        let copyrightBytes = try stringData(storedCopyright, field: "copyright")
        let infoBytes = try stringData(info, field: "info")
        if let dosFiles {
            return try dosAssembly(dosFiles, name: nameBytes, copyright: copyrightBytes, info: infoBytes)
        }
        return """
                include "whdload.i"
                section SlaveCode,code

        SlaveHeader:
                SLAVE_HEADER
                dc.w    17                      ; Minimum WHDLoad version
                dc.w    0                       ; Flags
                dc.l    \(baseMemory)           ; Base memory (bytes)
                dc.l    0                       ; ExecInstall
                dc.w    Start-SlaveHeader        ; GameLoader
                dc.w    0                       ; CurrentDir
                dc.w    0                       ; DontCache
                dc.b    0                       ; Debug key
                dc.b    0                       ; Quit key (configure with a game loader)
                dc.l    \(expansionMemory)      ; Expansion memory (bytes)
                dc.w    SlaveName-SlaveHeader
                dc.w    SlaveCopyright-SlaveHeader
                dc.w    SlaveInfo-SlaveHeader
                dc.w    0                       ; Kickstart name
                dc.l    0                       ; Kickstart size
                dc.w    0                       ; Kickstart CRC
                dc.w    0                       ; Configuration

        SlaveName:
        \(nameBytes)
        SlaveCopyright:
        \(copyrightBytes)
        SlaveInfo:
        \(infoBytes)
                even

        Start:
                ; A0 holds the resload API base on entry.
                ; Replace the immediate exit with your program loader.
                move.l  #TDREASON_OK,-(a7)
                jmp     (resload_Abort,a0)

        """
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    func stringData(_ value: String, field: String) throws -> String {
        // Byte directives keep project metadata out of the assembler's string parser.
        guard let encoded = value.data(using: .isoLatin1),
              encoded.count <= 255,
              encoded.allSatisfy({
                  (32...126).contains($0) || $0 >= 160 || (field == "info" && $0 == 10)
              }) else {
            throw BuilderError.message("The \(field) field must use printable Latin-1 text up to 255 bytes. Only info may contain line breaks.")
        }
        let bytes = Array(encoded) + [0]
        return stride(from: 0, to: bytes.count, by: 16).map { offset in
            let operands = bytes[offset..<min(offset + 16, bytes.count)].map(String.init).joined(separator: ",")
            return "        dc.b    \(operands)"
        }.joined(separator: "\n")
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


}

package enum BuilderError: LocalizedError {
    case message(String)

    package var errorDescription: String? {
        switch self {
        case .message(let description): description
        }
    }
}
