# WSB · WHDLoad Slave Builder design

WSB generates editable Motorola 68000 assembly and builds it into Amiga Hunk `.slave` executables. It automates the slave header, common loader patterns, and install packaging. Authors supply the original program and its data and write any title-specific patches.

## Current implementation

- **Host and interfaces.** WSB ships as a Swift 6 package targeting macOS 13 or later, with a native SwiftUI app and the `wsb` command-line tool. The app opens in Guided Setup for building and testing an install from a compiled Amiga executable. Manual Builder provides direct control over source and assembly. The CLI reads JSON project files and exposes `generate` and `build`. See [Examples](Examples) for the current project format.
- **Templates.** Blank emits a WHDLoad v17 header and an entry point that immediately exits. OS3.x 2MB/2MB targets WHDLoad 19, boots Kickstart 3.1 through KickEmu, and launches a named CLI executable from the install's `data` directory. It supports the AGA requirement flag and uses F10 as the quit key.
- **Assembly.** Both interfaces use vasm and the WHDLoad and Amiga NDK includes. The app can discover or install missing tools. A failed assembly preserves the previous binary.
- **Testing in FS-UAE.** The app launches an existing FS-UAE profile with a disposable boot drive containing WHDLoad, the slave, and a copy of its sibling `data` directory. It does not mount the drives configured in the profile. Users supply the emulator and any Kickstart ROM and RTB files.
- **Export.** The app creates an uncompressed LHA archive with the slave, its data, and a Workbench project icon configured to launch WHDLoad with PRELOAD. It can reuse artwork from a matching classic tool icon. Exporting to a drive with the THEA1200 WHDLoad package automatically adds or updates its launch database entry.
- **Distribution.** WSB is MIT-licensed. Third-party tools retain their own terms. The repository does not ship commercial game data, Kickstart ROMs, or third-party tool archives.

## Architecture

`WSBCore` owns project validation, assembly source generation, assembler invocation, tool setup, FS-UAE drive staging, and archive export. The CLI and macOS app call that core. The current core uses Swift and Foundation and includes macOS-oriented process and setup code. Linux and Windows support requires validating the portable pieces and adapting the host integrations. A native AmigaOS port would need a separate feasibility pass.

JSON describes the current header metadata, memory sizes, and optional AmigaDOS loader settings. Extend that format as new behaviour lands. Keep generated source readable so authors can retain and edit it after generation.

## Roadmap

| Order | Work | Completion check |
| --- | --- | --- |
| Done | Verify AmigaDOS start and clean exit in FS-UAE | The smoke test observes an original executable running under a generated slave and verifies the outer AmigaDOS startup sequence resumes after the executable returns. |
| Done | Verify the F10 quit hook | Replay F10 to a running fixture in FS-UAE 3.1.66 and verify that WHDLoad exits successfully. |
| 2 | Inspect ADF images | Report format, bootblock and checksum, OFS/FFS file listings, and startup sequence. Use synthetic fixtures and recommend a loader template from the evidence. |
| 3 | Extend loader templates | Add bootblock and raw-track scaffolds, disk identification, configurable quit keys, and save stubs. Keep the manual work visible for custom loaders. |
| 4 | Complete the release workflow | Generate an install readme, add golden files for source and binaries, and expose build, package, and test from a single CLI workflow. |
| 5 | Extend platform support | Validate the CLI on Linux and Windows. Evaluate an AmigaOS 3.1+ command-line port separately. |

IPF input, executable analysis, and an Amiga GUI are longer-term candidates. Automated patch discovery is outside the scope of WSB.

### Disk inspection and loader selection

Keep inspection read-only. Begin with standard ADF geometry and identify unsupported image formats explicitly. Validate bootblock checksums and distinguish a standard AmigaDOS bootblock from custom boot code. For OFS and FFS, report files, sizes, and the startup sequence when present. Use the evidence to suggest OS3.x 2MB/2MB, bootblock, raw-track, or Blank. Report uncertainty when a standard ADF cannot describe the original track layout.

OS3.x 2MB/2MB is the complete template for compatible CLI programs. Bootblock and raw-track templates provide a starting point for authors who need to redirect disk reads or adapt their own patches. For more complex loaders, keep Blank available alongside the disk report. A future patch scaffold should document the intended address and verify expected original bytes before applying a user-authored change.

### Native AmigaOS feasibility

The stretch target is AmigaOS 3.1 on a 68000 or later. Start with an AmigaDOS command line and vasm integration. Evaluate streaming disk reads for memory-constrained machines and keep filesystem and process APIs behind platform boundaries as the host CLI becomes portable. A GadTools interface and an assembler-free runtime are optional follow-on work.

## Verification

[Scripts/check.sh](Scripts/check.sh) runs the Swift build and test suite, assembles both templates, checks blank-template reproducibility, and verifies that failed assembly preserves the previous output. The core suite covers source generation, tool installation, emulator staging, and archive export.

The opt-in emulator smoke test supplements host validation and uses the same FS-UAE staging code as the app. It checks a marker written by the original fixture under KickEmu and a separate marker written by the outer AmigaDOS startup sequence after WHDLoad returns. The opt-in F10 test uses FS-UAE 3.1.66 input replay and checks the WHDLoad exit status independently of the fixture’s normal return path. See the [README](README.md#verify) for the local inputs and command. Compatibility and playability of a specific title still require testing that title.

## References

- [WHDLoad autodocs](https://whdload.de/docs/autodoc.html)
- [amitools](https://github.com/cnvogelg/amitools)
- [FS-UAE documentation](https://fs-uae.net/docs/)
