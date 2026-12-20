import Foundation
import WSBCore

let usage = """
Usage:
  wsb --version
  wsb generate <project.json> <output.s>
  wsb build <source.s> <output.slave> <vasmm68k_mot> <whdload-includes> <ndk-includes>
"""

func run(_ arguments: [String]) throws {
    switch (arguments.first, arguments.count) {
    case (nil, 0), ("--help", 1), ("-h", 1):
        print(usage)
    case ("--version", 1):
        guard let versionFile = Bundle.module.url(forResource: "VERSION", withExtension: nil) else {
            throw BuilderError.message("The WSB version file is missing.")
        }
        let version = try String(contentsOf: versionFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        print("WSB v\(version)")
    case ("generate", 3):
        let project = URL(fileURLWithPath: arguments[1]).standardizedFileURL
        let output = URL(fileURLWithPath: arguments[2]).standardizedFileURL
        let data = try Data(contentsOf: project)
        let assembly = try JSONDecoder().decode(SlaveProject.self, from: data).assembly()
        try Data(assembly.utf8).write(to: output, options: .withoutOverwriting)
        print("Generated \(output.path)")
    case ("build", 6):
        let paths = arguments.dropFirst().map { URL(fileURLWithPath: $0).standardizedFileURL }
        try Assembler.build(source: paths[0], output: paths[1], executable: paths[2], includes: paths[3], ndk: paths[4])
        print("Built \(paths[1].path)")
    default:
        throw BuilderError.message(usage)
    }
}
//---------------------------------------------------------------------------------------------------------------------------------//


do {
    try run(Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data("wsb: \(error.localizedDescription)\n".utf8))
    exit(1)
}
