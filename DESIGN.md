# WHDLoad slave builder: design document

Dec 20, 2026 · @Sikosis

## Summary and recommendation

Build a cross-platform command-line tool with a thin GUI (working name **SlaveSmith**) for macOS, Windows and Linux first, and ship a small native AmigaOS 3.1+ build of the same core later as a stretch goal. A slave cannot be fully generated from a game, because the patching is reverse-engineering work. What can be automated is everything around it: the slave header, disk and file loading, CRC checks, quit key, options, icon, readme and release packaging.

Three decisions drive the rest of this document:

- **Scope:** automate the boilerplate and the common loader patterns. Leave game-specific patches to the human, with good scaffolding.
- **Platform:** the host tool runs on a modern machine and drives vasm and an emulator for testing. A native Amiga port is feasible but slow to iterate on, so it comes second.
- **Output:** generate readable 68k assembly source, assembled with vasm, rather than hand-writing binary hunks. The author can then keep editing the result.

I found no existing tool that does this. What exists is hand-written slaves built from the WHDLoad developer package templates, and small helpers such as PowerShell scripts that only read slave metadata ([henrikstengaard/amiga-whdload-game-scripts](https://github.com/henrikstengaard/amiga-whdload-game-scripts)). Treat that as “I could not find one”, not as proof none exists.

## Background: what a slave is

A slave is a small 68k executable that tells WHDLoad how to run one specific program from a hard drive. WHDLoad loads the slave, allocates the memory it asks for, resets the hardware to a known state, and calls the slave. The slave then loads the program’s data, patches it so it no longer touches the floppy drive or misbehaves from a hard drive, and starts it. WHDLoad documents this interface in its autodocs ([whdload.de/docs/autodoc.html](https://whdload.de/docs/autodoc.html)).

Every slave has the same parts:

- **A fixed header** (the `Slave` structure from the developer package’s `whdload.i`): identification string, required WHDLoad version, flags, base memory size, optional expansion memory, game-loader entry point, current directory, quit key, name, copyright and info strings, and optionally a Kickstart name, size and CRC. Field names and offsets must be taken from the include file of the WHDLoad version targeted.
- **A loader routine** that WHDLoad calls with the `resload` base in `A0`. It uses `resload_` functions such as `DiskLoad`, `LoadFile`, `CRC16`, `Decrunch`, `Patch` and `Abort`.
- **Patches** that fix the original code: replace trackloader calls, skip copy protection, replace OS or hardware accesses, fix timing, and add a quit hook.
- **An install package**: icon, readme in the standard template, and either a disk image made with WHDLoad’s Imager or the game’s files copied out.

The first two parts and the fourth are the same shape for most games. The third is where the time goes, and it is different for every game. That split is what the tool is built around.

## Goals, non-goals and tiers of automation

The tool aims to take a slave author from “I have a disk image” to “I have a booting, quittable slave” in minutes, and to leave a clean source file for the real patching work.

**Goals**

- Generate a complete, assemblable slave project from a short project file.
- Inspect disk images (ADF, and later IPF and extracted file sets) and report format, bootblock type, files and loader style.
- Cover the common loader patterns with ready-made, tested code.
- Build, package and test with one command.
- Run on macOS, Windows and Linux, with the same core reusable on AmigaOS 3.1+.

**Non-goals**

- Automatically cracking protection or finding patches in arbitrary games.
- Distributing game data, Kickstart ROMs or any copyrighted material.
- Replacing WHDLoad’s own Imager or the developer package.
- Producing slaves that WHDLoad maintainers would call “official” without human review.

**Tiers.** The tool is useful at three levels of difficulty. Each tier builds on the one before.

| Tier | Game type | What the tool generates | Human work left |
| --- | --- | --- | --- |
| 1 | Standard AmigaDOS files, no protection, no custom loader | Complete slave; works unmodified | Test and set the quit key |
| 2 | Bootblock or simple trackloader, known protection | Slave skeleton, disk loader and patch list scaffold | Write 1 to 5 patches |
| 3 | Custom loaders, heavy hardware banging, self-modifying code | Header, build, package, test harness and an annotated disk report | Most of the slave |

Tier 1 is where the tool alone saves the work. Tier 2 is where it saves the repetitive part. Tier 3 only gets scaffolding, and the document should say so honestly in the tool’s own output.

## Platform decision

Building the tool on macOS or Windows is possible, because a slave is only a 68k Amiga hunk executable. Nothing in producing one needs an Amiga. Only running it needs WHDLoad, which runs on a real Amiga or an emulator.

Two existing pieces make the host route cheap. The vasm assembler is portable C and targets 68k with Motorola syntax. The amitools project provides Python libraries for hunk files, ADF handling and disk images ([cnvogelg/amitools](https://github.com/cnvogelg/amitools)). Emulators already accept a prepared WHDLoad drive image, and Amiberry has a WHDLoad panel ([Amiberry releases](https://github.com/midwan/amiberry/releases)), so an automated test loop is realistic.

| Option | Reach | Iteration speed | Assembler and tools | Test loop | Verdict |
| --- | --- | --- | --- | --- | --- |
| Host tool (macOS, Windows, Linux) | Everyone with a modern machine | Seconds per build | vasm cross-assembler; no Amiga needed | Emulator launched by the tool | **Primary target** |
| Native AmigaOS 3.1+ | Real hardware and emulator users | Slow on a stock 68000 or 68030 | vasm or Devpac installed on the Amiga | Test on the same machine | **Second target, same core** |
| Web page | Anyone with a browser | Fast | vasm compiled to WebAssembly | None; download only | Possible later, not planned |

The native build still has value. Some authors work entirely on an Amiga or an accelerated emulated one, and the 3.1 requirement keeps it usable on a stock A1200. The design below therefore keeps the core free of host-specific code, so the Amiga build is a port of the front end, not a rewrite.

## Architecture

All logic lives in one portable core library. Front ends only collect input and show results. The Generator is the heart of the tool, and the only module that knows about WHDLoad slave layout.

*Diagram: One portable core sits behind every front end (architecture · 3 front ends, 4 core modules, 2 external tools)*

Data flows left to right through the core: the Image reader hands a normalised view of the game to the Analyzer, which produces a report that the Generator turns into source, and the Packager wraps the result. Three rules keep the Amiga port cheap:

- The core uses only a small file and memory interface, with no host-specific calls.
- Front ends never touch slave layout; they call the core and print its results.
- Every external program (vasm, an emulator) is launched through one process-runner function that each platform implements once.

## Slave generation

The Generator turns a project file plus the Analyzer’s report into 68k assembly source. It assembles that source with vasm into the `.slave` file. The assembly is the deliverable, so the author can open it and keep editing.

**Project file.** One small text file describes the game. A sketch of the format:

```toml
[slave]
name      = "Example Game"
copy      = "1991 Example Software"
info      = "Installed by SlaveSmith"
version   = 1
whdload   = 17          # minimum WHDLoad version
basemem   = 0x80000     # chip memory used by the game
expmem    = 0x40000     # optional
quitkey   = "F10"

[source]
image     = "disk1.adf"
loader    = "dos-files"  # or bootblock, trackloader, custom
entry     = "ExampleGame"
crc16     = ["0x1234"]   # checked against the image

[[patch]]
at        = 0x1A2C
kind      = "nop-out"
note      = "skip protection check"
```

The field names above are a proposal for this tool. The slave header fields they map to come from the developer package’s `whdload.i`.

**Two ways to produce the slave.** I recommend the first, with the second kept for the native Amiga build.

| Approach | How it works | Strengths | Weaknesses |
| --- | --- | --- | --- |
| Template to source (recommended) | Fill assembly templates, assemble with vasm | Readable output; author can extend it; matches how slaves are written today | Needs vasm and the `whdload.i` include files on the machine |
| Generic runtime plus data | A prebuilt slave binary; the tool patches its header strings and appends a data table that drives it | No assembler needed; works on a bare Amiga | Fixed behaviour; hunk relocations and string patching must be exactly right; hard to extend |

**Template set.** Each template is a tested, complete slave for one loader pattern. The tool picks one from the Analyzer’s report or from `loader =` in the project file, then adds patch macros for the `[[patch]]` entries.

1. `dos-files`: loads named files from the disk image and starts the main executable.
2. `bootblock`: loads and runs the bootblock code under WHDLoad, with the disk-access calls redirected to `resload_DiskLoad`.
3. `trackloader`: reads raw tracks by number, for games that bypass AmigaDOS.
4. `blank`: header and loader stub only, for Tier 3 work.

Every template includes the quit-key hook, a CRC check against `resload_CRC16` that stops with a clear error on an unknown disk, and a `save` stub for high scores using `resload_SaveFile`.

## Analysis helpers

The Analyzer reads a disk image and reports what an author would otherwise find out by hand. Its output decides the tier and which template to use. All checks are read-only and never modify the image.

| Check | What it reports | Used for |
| --- | --- | --- |
| Image format | ADF size and track count; unsupported formats named clearly | Rejecting bad input early |
| Bootblock | Checksum validity, DOS type, whether the code is standard | Choosing `dos-files` or `bootblock` |
| Filesystem | OFS or FFS, file list, sizes, the startup sequence | Filling in `entry` and `[source]` |
| Track map | Which tracks hold data and which look non-standard | Flagging trackloader or protected disks |
| CRC16 | A checksum per disk for the identification check | The generated disk check |
| Executable scan | Hunk layout of the main executable and packer signatures | Planning decrunch and patch offsets |

A non-standard track map is the strongest signal that a disk is Tier 3. The tool must state this plainly in its report instead of generating a slave that looks finished but does not work.

**Patch scaffolding.** Patches are the part a human writes, so the tool gives them a fixed shape. A patch list entry names an address, a kind and a note. Supported kinds start small: `nop-out`, `replace-bytes`, `jump-to` a routine in the slave, and `call-resload` for redirecting a disk read. The generator turns each entry into a labelled block of source with the original bytes in a comment. Two checks make the result trustworthy: each patch verifies the expected original bytes before applying, and the slave stops with a message if they differ.

**Not in scope for the first release:** a disassembler, automatic protection detection, and IPF decoding. Authors already use dedicated reverse-engineering tools for those, and the generated source works with their output.

## Native AmigaOS 3.1+ design

The native build is the same core with an Amiga front end and a few deliberate limits. It targets AmigaOS 3.1 (library version 40) on a 68000 or better, so it must not rely on anything introduced in later releases. In particular it uses Intuition and GadTools for the GUI, not ReAction or MUI.

| Concern | Host build | Native Amiga build |
| --- | --- | --- |
| Compiler | Any C99 compiler | Cross-compiled with vbcc or a 68k GCC against the 3.1 NDK |
| User interface | Command line and optional GUI | AmigaDOS-style `ReadArgs` command line plus a GadTools wizard window |
| Memory | Whole image in memory | Stream the 880 KB disk image in blocks; keep the working set small for 1 to 2 MB machines |
| Assembler | vasm found on the path | vasm run through the system call interface if installed; otherwise the generic-runtime approach for Tier 1 |
| Process runner | Spawns child processes | `SystemTags()` |
| File names | Long names, any characters | 30-character filesystem limit; the tool validates and warns |
| Testing | Emulator launched by the tool | Run WHDLoad directly on the generated slave |

**Rules for keeping the core portable**

- Fixed-width integer types and explicit big-endian reads and writes everywhere; never cast a byte buffer to a struct.
- No dynamic allocation in loops, and no recursion deeper than a small fixed depth.
- All file access goes through the small interface from the architecture section.
- No locale, threads or floating point in the core.

**Order of work on the Amiga side.** First a command-line-only port that handles Tier 1 projects with the generic runtime. Then vasm integration. The GadTools wizard comes last, because the command line already covers every function and is easier to test.

## Testing and verification

A generated slave is only useful if it runs, and the tool cannot run it without an Amiga environment. Testing therefore has three layers, from cheapest to most realistic.

1. **Unit tests on the core, on the host.** ADF parsing, bootblock checksums, filesystem listing, CRC16 and source generation are tested against small synthetic images built by the test suite itself. No commercial game data is used or stored.
2. **Golden-file tests.** For each template, a fixed project file must produce byte-identical source and a byte-identical `.slave`. Any template change shows up as a diff a reviewer can read.
3. **Emulator smoke test.** The tool launches an emulator with a prepared WHDLoad drive image, runs the slave, and checks that WHDLoad starts and exits cleanly through the quit key. Amiberry and the libretro UAE core both use a WHDLoad drive image prepared with the Kickstart files in place, so the test runner can reuse that setup ([libretro-uae notes](https://github.com/lrmoreno007/libretro-uae)).

The smoke test proves the slave loads and quits. It cannot prove the game is playable, so the tool’s output says “builds and starts” rather than “works”.

Users must supply their own Kickstart ROMs and game images; the repository ships neither. A test image built from a tiny hand-written program, with no game code at all, covers the Tier 1 path in continuous integration.

## Milestones

The plan is ordered so that the tool is useful for real work at M3, and everything after that widens its reach. No dates are set; each milestone ends only when its gate is met.

*Diagram: Tier 1 on the host comes first and the Amiga port comes last (roadmap · 6 milestones, each with a gate)*

M3 is the first release worth publishing: it makes Tier 1 games fully automatic on the host. M4 is the riskiest, because it depends on how well the patch scaffolding fits real games, so it needs outside review before M5 and M6 are started.

## Risks and open questions

The largest risk is expectation: people may read “slave generator” as “one click for any game”. The tool’s reports and README must say that Tier 3 games get scaffolding only.

**Risks**

- **Tier 1 may be rarer than hoped.** Many games use custom loaders or protection. Early on, survey a sample of disk images to measure how many fall into each tier before investing in M4.
- **Include file licensing.** The tool needs `whdload.i` and related files from the WHDLoad developer package. Whether they may be redistributed with the tool is unconfirmed, so the safe design has users point the tool at their own copy.
- **WHDLoad version drift.** Header fields and `resload_` functions change between WHDLoad versions. The tool should pin a minimum version in the generated slave and be regression-tested against more than one.
- **Copyright.** The tool, its tests and its repository must contain no game code, Kickstart ROMs or disk images from commercial titles.
- **Native port effort.** The 3.1 port adds a second toolchain and test environment. It is deliberately last so the host tool is not blocked by it.

**Open questions**

- [ ] Is the core written in C99 from the start, or prototyped in Python with amitools first and ported later?
- [ ] Which vasm and which developer-package version is the supported baseline?
- [ ] Should the tool target the WHDLoad community (permissive licence, public repository) or personal use?
- [ ] Is IPF input wanted at M4, given it needs an external decoder library?
- [ ] Should generated slaves carry a marker string identifying the tool, so authors and maintainers can tell them apart from hand-written ones?

## Sources

- [WHDLoad autodocs](https://whdload.de/docs/autodoc.html)
- [WHDLoad, Wikipedia](https://en.wikipedia.org/wiki/WHDLoad)
- [amitools](https://github.com/cnvogelg/amitools)
- [Amiberry releases](https://github.com/midwan/amiberry/releases)
- [libretro-uae notes on WHDLoad images](https://github.com/lrmoreno007/libretro-uae)
- [amiga-whdload-game-scripts](https://github.com/henrikstengaard/amiga-whdload-game-scripts)

Sources were found by search on 2026-12-20; only the first was read in part. Items about slave header layout and `resload_` names should be checked against the developer package before implementation.
