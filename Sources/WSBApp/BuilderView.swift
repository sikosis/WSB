import SwiftUI
import UniformTypeIdentifiers
import WSBCore

private enum LoaderTemplate: String, CaseIterable, Identifiable {
    case blank = "Blank"
    case dosFiles = "OS3.1 2MB/2MB"

    var id: Self { self }
}

private enum BuilderMode: String, CaseIterable, Identifiable {
    case guided = "Guided Setup"
    case manual = "Manual Builder"

    var id: Self { self }
}

private enum GuidedStep {
    case executable
    case build
    case test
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

    @State private var mode = BuilderMode.guided
    @State private var guidedStep = GuidedStep.executable
    @State private var guidedExecutable: URL?
    @State private var guidedAssets: [URL] = []
    @State private var guidedName = ""
    @State private var guidedAGA = false
    @State private var guidedBaseMemory = "2048"
    @State private var guidedExpansionMemory = "2048"
    @State private var guidedSource: URL?
    @State private var guidedSlave: URL?
    @State private var detectedKickstarts: URL?

    private var isBusy: Bool {
        isBuilding || isRunning || isExporting || setupStatus != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Workflow", selection: $mode) {
                ForEach(BuilderMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 300)
            .padding()
            .disabled(isBusy)

            Divider()
            switch mode {
            case .guided: guidedSetup
            case .manual: manualBuilder
            }
        }
        .task {
            guard fsUAEKickstartsPath.isEmpty else { return }
            detectedKickstarts = await Task.detached(priority: .utility) {
                Self.findDefaultKickstarts()
            }.value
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

    private var guidedSetup: some View {
        VStack(spacing: 0) {
            Form {
                switch guidedStep {
                case .executable: guidedExecutableStep
                case .build: guidedBuildStep
                case .test: guidedTestStep
                }
            }
            .formStyle(.grouped)
            .disabled(isBusy)

            Divider()
            HStack(spacing: 12) {
                operationStatus
                if guidedStep != .executable {
                    Button("Back") { guidedStep = guidedStep == .test ? .build : .executable }
                        .disabled(isBusy)
                }
                if guidedStep == .test {
                    Button("Start Again") { resetGuidedSetup() }
                        .disabled(isBusy)
                }
                Spacer()
                switch guidedStep {
                case .executable:
                    Button("Continue") { guidedStep = .build }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(guidedExecutable == nil)
                case .build:
                    Button("Build Slave…", action: buildGuidedInstall)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(isBusy || !guidedToolsReady)
                case .test:
                    Button("Run in FS-UAE", action: testGuidedInstall)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                        .disabled(isBusy || !guidedEmulatorReady)
                }
            }
            .padding()
        }
    }

    private var guidedExecutableStep: some View {
        Section("1. Choose your Amiga program") {
            LabeledContent("Executable") {
                HStack {
                    Text(guidedExecutable?.lastPathComponent ?? "Choose the compiled program")
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Choose Executable…", action: chooseGuidedExecutable)
                }
            }
            if let guidedExecutable {
                let folder = guidedExecutable.deletingLastPathComponent()
                if folder.lastPathComponent.caseInsensitiveCompare("data") == .orderedSame {
                    Text("The existing data folder will be copied into the new install.")
                        .foregroundStyle(.secondary)
                } else {
                    LabeledContent("Game data") {
                        Button("Add Files or Folders…") { chooseGuidedAssets(in: folder) }
                    }
                    ForEach(guidedAssets, id: \.self) { asset in
                        LabeledContent(asset.lastPathComponent) {
                            Button("Remove") { guidedAssets.removeAll { $0 == asset } }
                                .accessibilityLabel("Remove \(asset.lastPathComponent)")
                        }
                    }
                    Text("Add any files and folders the program uses, keeping their original names.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var guidedBuildStep: some View {
        Section("2. Build your slave") {
            TextField("Install name", text: $guidedName)
            LabeledContent("Preset", value: LoaderTemplate.dosFiles.rawValue)
            Toggle("Require AGA chipset", isOn: $guidedAGA)
            DisclosureGroup("Memory settings") {
                TextField("Base memory (KiB)", text: $guidedBaseMemory)
                TextField("Expansion memory (KiB)", text: $guidedExpansionMemory)
                kickEmuMemoryNote
            }
            Text("Choose where to create a new install folder containing editable source, the slave, and a copy of your game data.")
                .foregroundStyle(.secondary)
        }
        Section("Assembly tools") {
            if guidedToolsReady {
                Label("Assembly tools ready", systemImage: "checkmark.circle")
            } else {
                Button("Set Up Assembly Tools") { setupAssemblyTools(requiresKickEmu: true) }
                ForEach(AssemblyTool.allCases.filter { url(for: $0, requiresKickEmu: true) == nil }) { item in
                    LabeledContent(item.rawValue) {
                        Button("Choose…") { choose(item) }
                            .accessibilityLabel("Choose \(item.rawValue)")
                    }
                }
            }
        }
    }

    @ViewBuilder private var guidedTestStep: some View {
        Section("3. Test in FS-UAE") {
            if let guidedSlave {
                LabeledContent("Built slave") {
                    HStack {
                        Text(guidedSlave.lastPathComponent)
                        Button("Show in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([guidedSlave])
                        }
                    }
                }
                Button("Open in Manual Builder", action: openGuidedInstallInManualBuilder)
            }
            Text("Press F10 in the emulator to return to the AmigaDOS shell. Close FS-UAE to return to WSB.")
                .foregroundStyle(.secondary)
        }
        Section("Emulator setup") {
            if fsUAEApplication == nil {
                Text("Install FS-UAE to run the slave.")
            }
            emulatorSettings
            if !FileManager.default.isReadableFile(atPath: fsUAEProfile.path) {
                Text("Choose a working FS-UAE machine profile.")
            }
            if fsUAEKickstarts.map(FSUAERun.hasKickstartPair) != true {
                Text("Choose a folder containing a matching Kickstart 3.1 ROM and RTB.")
            }
        }
    }

    private var guidedToolsReady: Bool {
        AssemblyTool.allCases.allSatisfy { url(for: $0, requiresKickEmu: true) != nil }
    }

    private var guidedEmulatorReady: Bool {
        fsUAEApplication != nil && FileManager.default.isReadableFile(atPath: fsUAEProfile.path)
            && fsUAEKickstarts.map(FSUAERun.hasKickstartPair) == true
            && url(for: .whdload, requiresKickEmu: true) != nil
    }

    private func chooseGuidedExecutable() {
        let panel = NSOpenPanel()
        panel.prompt = "Choose"
        panel.message = "Choose a compiled Amiga executable."
        panel.directoryURL = guidedExecutable?.deletingLastPathComponent()
        guard panel.runModal() == .OK, let executable = panel.url else { return }
        do {
            try GuidedInstall.validateExecutable(executable)
            if guidedExecutable != executable {
                guidedExecutable = executable
                guidedAssets = []
                guidedName = executable.deletingPathExtension().lastPathComponent
            }
        } catch {
            failure = error.localizedDescription
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func chooseGuidedAssets(in folder: URL) {
        let panel = NSOpenPanel()
        panel.prompt = "Add"
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.directoryURL = folder
        guard panel.runModal() == .OK else { return }
        for asset in panel.urls where asset != guidedExecutable && !guidedAssets.contains(asset) {
            guidedAssets.append(asset)
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func buildGuidedInstall() {
        guard let program = guidedExecutable, let assembler = url(for: .assembler),
              let includes = url(for: .whdload, requiresKickEmu: true), let ndk = url(for: .ndk) else { return }
        guard let base = UInt32(guidedBaseMemory), base <= UInt32.max / 1024,
              let expansion = UInt32(guidedExpansionMemory), expansion <= UInt32.max / 1024 else {
            failure = "Enter both memory sizes as whole numbers in KiB."
            return
        }
        let project = SlaveProject(
            name: guidedName, copyright: "", info: "", baseMemory: base * 1024, expansionMemory: expansion * 1024,
            dosFiles: DOSFiles(executable: program.lastPathComponent, requiresAGA: guidedAGA)
        )
        let folder = program.deletingLastPathComponent()
        let panel = NSSavePanel()
        panel.title = "Create WHDLoad Install"
        panel.prompt = "Create"
        panel.nameFieldStringValue = program.deletingPathExtension().lastPathComponent + " WHDLoad"
        panel.canCreateDirectories = true
        panel.directoryURL = folder.lastPathComponent.caseInsensitiveCompare("data") == .orderedSame
            ? folder.deletingLastPathComponent().deletingLastPathComponent() : folder
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        let install = GuidedInstall(executable: program, assets: guidedAssets, project: project)
        isBuilding = true
        Task {
            defer { isBuilding = false }
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try install.build(in: destination, assembler: assembler, includes: includes, ndk: ndk)
                }.value
                guidedSource = result.source
                guidedSlave = result.slave
                guidedStep = .test
            } catch {
                failure = error.localizedDescription
            }
        }
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func testGuidedInstall() {
        guard let guidedSlave, let includes = url(for: .whdload, requiresKickEmu: true) else { return }
        runInFSUAE(slave: guidedSlave, includes: includes)
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func openGuidedInstallInManualBuilder() {
        guard let guidedExecutable, let guidedSource, let guidedSlave else { return }
        template = .dosFiles
        gameFile = guidedSlave.deletingLastPathComponent().appendingPathComponent("data")
            .appendingPathComponent(guidedExecutable.lastPathComponent)
        executableName = guidedExecutable.lastPathComponent
        name = guidedName
        copyright = ""
        info = ""
        requiresAGA = guidedAGA
        baseMemory = guidedBaseMemory
        expansionMemory = guidedExpansionMemory
        source = guidedSource
        output = guidedSlave
        exportedArchive = nil
        mode = .manual
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func resetGuidedSetup() {
        guidedStep = .executable
        guidedExecutable = nil
        guidedAssets = []
        guidedName = ""
        guidedAGA = false
        guidedBaseMemory = "2048"
        guidedExpansionMemory = "2048"
        guidedSource = nil
        guidedSlave = nil
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private var kickEmuMemoryNote: some View {
        Text("KickEmu adds 512 KiB to the expansion memory shown above for the Kickstart ROM.")
            .font(.callout)
            .foregroundStyle(.secondary)
    }

    private var manualBuilder: some View {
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
                    if template == .dosFiles {
                        kickEmuMemoryNote
                    }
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
                    emulatorSettings
                }
            }
            .formStyle(.grouped)
            .disabled(isBusy)

            Divider()
            HStack(spacing: 12) {
                operationStatus
                if !isBusy {
                    manualOutput
                }
                Spacer()
                Button("Export WHDLoad Archive…", action: exportArchive)
                    .disabled(output == nil || isBusy)
                Button("Run in FS-UAE", action: runInFSUAE)
                    .disabled(output == nil || isBusy)
                Button("Assemble Slave…", action: assemble)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(source == nil || isBusy)
            }
            .padding()
        }
    }

    @ViewBuilder private var emulatorSettings: some View {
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

    @ViewBuilder private var operationStatus: some View {
        if let setupStatus {
            ProgressView().controlSize(.small)
            Text(setupStatus)
        } else if isBuilding {
            ProgressView().controlSize(.small)
            Text("Assembling…")
        } else if isRunning {
            ProgressView().controlSize(.small)
            Text("Running in FS-UAE…")
        } else if isExporting {
            ProgressView().controlSize(.small)
            Text("Exporting…")
        }
    }

    @ViewBuilder private var manualOutput: some View {
        if let result = exportedArchive ?? output {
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
    }

    @ViewBuilder private var toolchainControls: some View {
        Button("Set Up Assembly Tools") { setupAssemblyTools(requiresKickEmu: template == .dosFiles) }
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


    func url(for item: AssemblyTool, requiresKickEmu: Bool = false) -> URL? {
        item.detect(preferred: preferredURL(for: item), workspace: toolchainWorkspace,
                    requiresKickEmu: requiresKickEmu)
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func setupAssemblyTools(requiresKickEmu: Bool) {
        setupStatus = "Checking assembly tools…"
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
        return detectedKickstarts
    }

    // Downloads may be slow or require access approval. Keep discovery off the UI thread.
    private nonisolated static func findDefaultKickstarts() -> URL? {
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
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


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


    private var fsUAEApplication: URL? {
        let installed = URL(fileURLWithPath: "/Applications/FS-UAE.app")
        return FileManager.default.fileExists(atPath: installed.path) ? installed
            : NSWorkspace.shared.urlForApplication(withBundleIdentifier: "no.fengestad.fs-uae")
    }

    private func runInFSUAE() {
        guard let output, let includes = url(for: .whdload) else { return }
        runInFSUAE(slave: output, includes: includes)
    }
    //---------------------------------------------------------------------------------------------------------------------------------//


    private func runInFSUAE(slave: URL, includes: URL) {
        let profile = fsUAEProfile
        guard FileManager.default.isReadableFile(atPath: profile.path) else {
            failure = "Choose your .fs-uae profile under FS-UAE Settings."
            return
        }
        guard let application = fsUAEApplication else {
            failure = "Install FS-UAE before running the slave."
            return
        }
        let whdload = includes.deletingLastPathComponent().appendingPathComponent("C/WHDLoad")
        let run = FSUAERun(slave: slave, profile: profile, whdload: whdload, kickstarts: fsUAEKickstarts)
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
