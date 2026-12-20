import SwiftUI
import UniformTypeIdentifiers
import WSBCore

private enum LoaderTemplate: String, CaseIterable, Identifiable {
    case blank = "Blank"
    case dosFiles = "AmigaDOS Files"

    var id: Self { self }
}

struct BuilderView: View {
    @AppStorage("assemblerPath") private var assembler = ""
    @AppStorage("whdloadPath") private var whdload = ""
    @AppStorage("ndkPath") private var ndk = ""
    @AppStorage("fsUAEProfilePath") private var fsUAEProfilePath = ""
    @AppStorage("fsUAEKickstartsPath") private var fsUAEKickstartsPath = ""

    @State private var template = LoaderTemplate.blank
    @State private var gameFile: URL?
    @State private var executableName = ""
    @State private var requiresAGA = false
    @State private var name = "Blank"
    @State private var copyright = ""
    @State private var info = ""
    @State private var baseMemory = "512"
    @State private var expansionMemory = "0"
    @State private var source: URL?
    @State private var output: URL?
    @State private var setupStatus: String?
    @State private var isBuilding = false
    @State private var isRunning = false
    @State private var isExporting = false
    @State private var exportedArchive: URL?
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Slave header") {
                    Picker("Template", selection: $template) {
                        ForEach(LoaderTemplate.allCases) { template in
                            Text(template.rawValue).tag(template)
                        }
                    }
                    .onChange(of: template) { selection in
                        if selection == .dosFiles, baseMemory == "512", expansionMemory == "0" {
                            baseMemory = "2048"
                            expansionMemory = "2048"
                        }
                    }
                    TextField("Name", text: $name)
                    TextField("Copyright", text: $copyright)
                        .help("Enter the year and owner. WHDLoad adds the copyright symbol.")
                    TextField("Info", text: $info, axis: .vertical)
                        .lineLimit(1...3)
                    TextField("Base memory (KiB)", text: $baseMemory)
                    TextField("Expansion memory (KiB)", text: $expansionMemory)
                }
                if template == .dosFiles {
                    Section("AmigaDOS loader") {
                        HStack {
                            TextField("Executable filename", text: $executableName)
                            Button("Choose Executable…", action: chooseExecutable)
                        }
                        Toggle("Require AGA chipset", isOn: $requiresAGA)
                        Text("Keep the executable and its assets in a data folder beside the slave. KickEmu needs a supported Kickstart 3.1 ROM and RTB on the Amiga.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Spacer()
                    Button("Generate Source…", action: generate)
                        .keyboardShortcut("g", modifiers: .command)
                }
                Section("Assembly") {
                    LabeledContent("Source file") {
                        HStack {
                            Text(source?.lastPathComponent ?? "Generate or choose a source file")
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(.secondary)
                                .help(source?.path ?? "")
                            Button("Choose Source…", action: chooseSource)
                                .keyboardShortcut("o", modifiers: .command)
                        }
                    }
                    toolchainControls
                }
                DisclosureGroup("FS-UAE Settings") {
                    LabeledContent("Launcher profile") {
                        HStack {
                            Text(fsUAEProfile.lastPathComponent)
                                .help(fsUAEProfile.path)
                            Button("Choose Profile…") {
                                chooseFSUAEPath($fsUAEProfilePath, current: fsUAEProfile, directory: false)
                            }
                        }
                    }
                    LabeledContent("WHDLoad Kickstarts") {
                        HStack {
                            Text(fsUAEKickstarts?.lastPathComponent ?? "Choose the ROM and RTB folder")
                                .help(fsUAEKickstarts?.path ?? "")
                            Button("Choose Kickstarts…") {
                                chooseFSUAEPath($fsUAEKickstartsPath, current: fsUAEKickstarts, directory: true)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(isBuilding || isRunning || isExporting || setupStatus != nil)

            Divider()
            HStack(spacing: 12) {
                if let setupStatus {
                    ProgressView()
                        .controlSize(.small)
                    Text(setupStatus)
                } else if isBuilding {
                    ProgressView()
                        .controlSize(.small)
                    Text("Assembling…")
                } else if isRunning {
                    ProgressView()
                        .controlSize(.small)
                    Text("Running in FS-UAE…")
                } else if isExporting {
                    ProgressView()
                        .controlSize(.small)
                    Text("Exporting…")
                } else if let result = exportedArchive ?? output {
                    Label(result.lastPathComponent, systemImage: "checkmark.circle")
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([result])
                    }
                } else if template == .blank {
                    Text("The blank template exits immediately when run.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Export WHDLoad Archive…", action: exportArchive)
                    .disabled(output == nil || isBuilding || isRunning || isExporting || setupStatus != nil)
                Button("Run in FS-UAE", action: runInFSUAE)
                    .disabled(output == nil || isBuilding || isRunning || isExporting || setupStatus != nil)
                Button("Assemble Slave…", action: assemble)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(source == nil || isBuilding || isRunning || isExporting || setupStatus != nil)
            }
            .padding()
        }
        .sheet(isPresented: Binding(
            get: { failure != nil },
            set: { if !$0 { failure = nil } }
        )) {
            VStack(alignment: .leading, spacing: 16) {
                Text("WSB couldn’t complete the operation")
                    .font(.headline)
                ScrollView {
                    Text(failure ?? "")
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 240)
                HStack {
                    Spacer()
                    Button("OK") { failure = nil }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 500)
        }
    }

    @ViewBuilder private var toolchainControls: some View {
        Button("Set Up Assembly Tools", action: setupAssemblyTools)
        ForEach(AssemblyTool.allCases) { item in
            LabeledContent(item.rawValue) {
                HStack {
                    Text(url(for: item)?.path ?? "Choose a location")
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                        .help(url(for: item)?.path ?? item.rawValue)
                    Button("Choose…") {
                        choose(item)
                    }
                    .accessibilityLabel("Choose \(item.rawValue)")
                }
            }
        }
    }

    private var toolchainWorkspace: URL {
        Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
    }

    private func preferredURL(for item: AssemblyTool) -> URL? {
        let path = preference(for: item).wrappedValue
        guard !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: item.selectsDirectory)
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    func url(for item: AssemblyTool) -> URL? {
        item.detect(preferred: preferredURL(for: item), workspace: toolchainWorkspace)
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func setupAssemblyTools() {
        setupStatus = "Checking assembly tools…"
        let requiresKickEmu = template == .dosFiles
        Task {
            defer { setupStatus = nil }
            var failures: [String] = []
            for item in AssemblyTool.allCases {
                if let existing = item.detect(preferred: preferredURL(for: item), workspace: toolchainWorkspace,
                                              requiresKickEmu: requiresKickEmu) {
                    preference(for: item).wrappedValue = existing.path
                    continue
                }
                setupStatus = "Installing \(item.rawValue)…"
                do {
                    let installed = try await Task.detached(priority: .userInitiated) {
                        try await item.install()
                    }.value
                    preference(for: item).wrappedValue = installed.path
                } catch {
                    failures.append("\(item.rawValue): \(error.localizedDescription)")
                }
            }
            if !failures.isEmpty {
                failure = failures.joined(separator: "\n\n")
            }
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func preference(for item: AssemblyTool) -> Binding<String> {
        switch item {
        case .assembler: $assembler
        case .whdload: $whdload
        case .ndk: $ndk
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func choose(_ item: AssemblyTool) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = !item.selectsDirectory
        panel.canChooseDirectories = item.selectsDirectory
        panel.directoryURL = url(for: item).map { item.selectsDirectory ? $0 : $0.deletingLastPathComponent() }
        panel.prompt = "Choose"
        panel.message = "Choose the \(item.rawValue)."
        if panel.runModal() == .OK, let url = panel.url {
            preference(for: item).wrappedValue = url.path
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//

    private func generate() {
        do {
            guard let baseKiB = UInt32(baseMemory), baseKiB <= UInt32.max / 1024,
                  let expansionKiB = UInt32(expansionMemory), expansionKiB <= UInt32.max / 1024 else {
                throw BuilderError.message("Enter both memory sizes as whole numbers in KiB.")
            }
            let loader = template == .dosFiles
                ? DOSFiles(executable: executableName, requiresAGA: requiresAGA)
                : nil
            let project = SlaveProject(
                name: name, copyright: copyright, info: info,
                baseMemory: baseKiB * 1024, expansionMemory: expansionKiB * 1024, dosFiles: loader
            )
            let assembly = try project.assembly()
            let filename = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            let gameDirectory = loader != nil ? gameFile?.deletingLastPathComponent() : nil
            let installDirectory = gameDirectory?.lastPathComponent.lowercased() == "data"
                ? gameDirectory?.deletingLastPathComponent()
                : nil
            guard let destination = saveDestination(
                title: "Save Assembly Source", stem: filename, fileExtension: "s",
                directory: installDirectory ?? source?.deletingLastPathComponent()
            ) else { return }
            try Data(assembly.utf8).write(to: destination, options: .atomic)
            source = destination
            output = nil
            exportedArchive = nil
        } catch {
            failure = error.localizedDescription
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func chooseExecutable() {
        let panel = NSOpenPanel()
        panel.prompt = "Choose"
        panel.message = "Choose the AmigaDOS executable from the data folder."
        panel.directoryURL = gameFile?.deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url {
            executableName = url.lastPathComponent
            gameFile = url
            if name == "Blank" {
                name = url.deletingPathExtension().lastPathComponent
            }
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func chooseSource() {
        let panel = NSOpenPanel()
        panel.prompt = "Choose"
        panel.message = "Choose a Motorola 68000 assembly source file."
        panel.directoryURL = source?.deletingLastPathComponent()
        panel.allowedContentTypes = ["s", "asm"].compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK, let url = panel.url {
            source = url
            output = nil
            exportedArchive = nil
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func assemble() {
        guard let source else { return }
        guard let executable = url(for: .assembler), let includes = url(for: .whdload), let ndk = url(for: .ndk) else {
            failure = "Click Set Up Assembly Tools or choose the tool locations in the Assembly section."
            return
        }
        guard let destination = saveDestination(
            title: "Save WHDLoad Slave", stem: source.deletingPathExtension().lastPathComponent,
            fileExtension: "slave", directory: source.deletingLastPathComponent()
        ) else { return }

        isBuilding = true
        output = nil
        exportedArchive = nil
        Task {
            defer { isBuilding = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try Assembler.build(
                        source: source, output: destination, executable: executable,
                        includes: includes, ndk: ndk, captureDiagnostics: true
                    )
                }.value
                output = destination
            } catch {
                failure = error.localizedDescription
            }
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private var fsUAEProfile: URL {
        guard fsUAEProfilePath.isEmpty else { return URL(fileURLWithPath: fsUAEProfilePath) }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents/FS-UAE/Configurations/A4000.fs-uae")
    }

    private var fsUAEKickstarts: URL? {
        if !fsUAEKickstartsPath.isEmpty {
            return URL(fileURLWithPath: fsUAEKickstartsPath, isDirectory: true)
        }
        return Self.defaultKickstarts
    }

    private static let defaultKickstarts: URL? = {
        let files = FileManager.default
        let home = files.homeDirectoryForCurrentUser
        let standard = [
            home.appendingPathComponent("Documents/FS-UAE/Kickstarts"),
            home.appendingPathComponent("FS-UAE/Kickstarts")
        ]
        if let directory = standard.first(where: FSUAERun.hasKickstartPair) {
            return directory
        }
        let downloads = home.appendingPathComponent("Downloads")
        let packages = (try? files.contentsOfDirectory(at: downloads, includingPropertiesForKeys: nil)) ?? []
        return packages
            .filter { $0.lastPathComponent.hasPrefix("THEA1200-WHDLoad-package-") }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }
            .map { $0.appendingPathComponent("THEA1200/Kickstarts") }
            .first(where: FSUAERun.hasKickstartPair)
    }()

    private func chooseFSUAEPath(_ setting: Binding<String>, current: URL?, directory: Bool) {
        let panel = NSOpenPanel()
        panel.prompt = "Choose"
        panel.canChooseFiles = !directory
        panel.canChooseDirectories = directory
        panel.directoryURL = directory ? current : current?.deletingLastPathComponent()
        if !directory, let type = UTType(filenameExtension: "fs-uae") {
            panel.allowedContentTypes = [type]
        }
        if panel.runModal() == .OK, let url = panel.url {
            setting.wrappedValue = url.path
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func runInFSUAE() {
        guard let output, let includes = url(for: .whdload) else { return }
        let profile = fsUAEProfile
        guard FileManager.default.isReadableFile(atPath: profile.path) else {
            failure = "Choose your .fs-uae profile under FS-UAE Settings."
            return
        }
        let installed = URL(fileURLWithPath: "/Applications/FS-UAE.app")
        let application = FileManager.default.fileExists(atPath: installed.path) ? installed
            : NSWorkspace.shared.urlForApplication(withBundleIdentifier: "no.fengestad.fs-uae") ?? installed
        let whdload = includes.deletingLastPathComponent().appendingPathComponent("C/WHDLoad")
        let run = FSUAERun(slave: output, profile: profile, whdload: whdload, kickstarts: fsUAEKickstarts)
        isRunning = true
        Task {
            defer { isRunning = false }
            do {
                let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("WSB-\(UUID())")
                try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
                defer { try? FileManager.default.removeItem(at: scratch) }
                let profile = try await Task.detached(priority: .userInitiated) {
                    try run.prepare(in: scratch)
                }.value
                let launch = NSWorkspace.OpenConfiguration()
                launch.arguments = [profile.path, "--base-dir=\(scratch.path)"]
                launch.createsNewApplicationInstance = true
                let emulator = try await NSWorkspace.shared.openApplication(at: application, configuration: launch)
                while !emulator.isTerminated {
                    try await Task.sleep(for: .milliseconds(500))
                }
            } catch {
                failure = error.localizedDescription
            }
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func exportArchive() {
        guard let output else { return }
        guard let destination = saveDestination(
            title: "Export WHDLoad Archive", stem: output.deletingPathExtension().lastPathComponent,
            fileExtension: "lha",
            directory: exportedArchive?.deletingLastPathComponent() ?? output.deletingLastPathComponent()
        ) else { return }

        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try WHDLoadArchive.export(slave: output, to: destination)
                }.value
                exportedArchive = destination
            } catch {
                failure = error.localizedDescription
            }
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func saveDestination(title: String, stem: String, fileExtension: String, directory: URL?) -> URL? {
        let panel = NSSavePanel()
        panel.title = title
        panel.prompt = "Save"
        panel.canCreateDirectories = true
        panel.directoryURL = directory
        if let type = UTType(filenameExtension: fileExtension) {
            panel.allowedContentTypes = [type]
            panel.nameFieldStringValue = stem
        } else {
            panel.nameFieldStringValue = "\(stem).\(fileExtension)"
        }
        return panel.runModal() == .OK ? panel.url : nil
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


}
