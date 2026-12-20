<p align="center">
  <img src="Assets/AppIcon.png" alt="WSB app icon" width="320" height="320">
</p>

# WSB · WHDLoad Slave Builder

WSB is a native macOS app and command-line tool for building WHDLoad installs. Generate editable Motorola 68000 assembly from the Blank or OS3.1 2MB/2MB template, then assemble it into an Amiga `.slave` executable. The app can set up missing assembly tools, run a slave in FS-UAE, and export an LHA install archive with a Workbench icon. An opt-in FS-UAE smoke test verifies that an AmigaDOS program starts and returns cleanly to the shell. See [DESIGN.md](DESIGN.md) for the roadmap.

## Requirements

- **Open the app or generate assembly source** with macOS 13 or later. Building WSB itself from this repository requires a Swift 6 toolchain.
- **Assemble a `.slave`** with vasm targeting Motorola-syntax 68k (`vasmm68k_mot`), the WHDLoad developer package and the AmigaOS 3.2 Native Development Kit. Build the vasm source with `make CPU=m68k SYNTAX=mot`. Select the WHDLoad directory containing `whdload.i` and the NDK assembly directory containing `exec/types.i`.
- **Run in FS-UAE** with a working emulator installation and machine profile. The OS3.1 2MB/2MB template also needs the matching Kickstart 3.1 ROM and RTB files.

Toolchain sources are available from [vasm](https://sun.hasenbraten.de/vasm/), the [vasm 2.0f mirror](https://github.com/siemens-mobile-hacks/vasm/tree/v2.0f), [WHDLoad](https://www.whdload.de/) and the [AmigaOS 3.2 NDK](https://developer.amigaos3.net/node/15). Lhasa can extract the NDK on systems where `tar` cannot read it. Local tools can be kept in the ignored `.tools/` directory.

## Use the macOS app

Download the macOS ZIP from [GitHub Releases](https://github.com/sikosis/WSB/releases), extract it, and open **WSB.app** in Finder. WSB v0.1 supports Apple silicon and Intel Macs. Local builds are in the hidden `.build` folder in the workspace. In Finder, use **Go → Go to Folder…** and enter the workspace path ending in `/.build`.

1. In **Guided Setup**, choose a compiled Amiga executable. If it already lives in a `data` folder, WSB copies that folder. Otherwise, add any game files or asset folders the program uses.
2. Review the **OS3.1 2MB/2MB** preset and enable **Require AGA chipset** if needed. Set up missing tools, then click **Build Slave…** and choose where to create the install. WSB puts editable assembly source, the `.slave`, and a copy of the game data in the new folder.
3. Click **Run in FS-UAE**. The test step shows which profile and Kickstart files WSB found and lets you choose them if needed. Press F10 to return to the AmigaDOS shell, then close FS-UAE to return to WSB.

Switch to **Manual Builder** for the Blank template, detailed slave headers, existing assembly sources, or WHDLoad archive export.

WSB builds vasm from its pinned source release if it cannot find a working copy. Extracting the NDK uses an installed `lha` or builds Lhasa locally. Both builds require Apple’s Command Line Tools. If prompted by WSB, run `xcode-select --install` in Terminal and try setup again. Provide your own ROM and RTB files for FS-UAE.

To rebuild the application bundle locally, run `Scripts/build-app.sh`.

## Build an AmigaDOS slave

1. Create an install folder with a `data` subfolder. Put the executable at the root of `data` and preserve the program’s asset layout.
2. In WSB, select **OS3.1 2MB/2MB** and choose the executable in `data`. Enable **Require AGA chipset** if the program requires AGA, and set the base and expansion memory for the program.
3. Use **Generate Source…** and **Assemble Slave…**, saving the slave beside `data`. On the Amiga, run it with WHDLoad 19 or later. KickEmu uses a supported Kickstart 3.1 image and matching RTB in `DEVS:Kickstarts`, such as `kick40068.A1200` and `kick40068.A1200.RTB`. F10 quits to the host system. See the [WHDLoad ROM requirements](https://www.whdload.de/docs/en/need.html).

KickEmu adds 512 KiB to the configured expansion memory for the Kickstart ROM. The template uses a standard CLI-loadable executable, passes no arguments and preserves the emulated filesystem for asset access. Programs that require Workbench startup or AmigaOS components absent from Kickstart 3.1 can need extra setup. The build needs the complete WHDLoad developer package, with `Src/sources` alongside `Include`.

## Run the assembled slave in FS-UAE

Click **Run in FS-UAE** after assembling. WSB reads `Documents/FS-UAE/Configurations/A4000.fs-uae` by default. Use **FS-UAE Settings → Choose Profile…** for a profile in a different location. WSB runs FS-UAE directly, using the profile’s machine, ROM and joystick settings on a temporary boot drive.

WSB takes WHDLoad from the developer package selected under **Assembly**. It looks for Kickstart 3.1 ROM and RTB pairs in the standard FS-UAE Kickstarts folders and the extracted THEA1200 WHDLoad package in Downloads. To select another location, use **Choose Kickstarts…**. The A4000 profile’s host ROM and the Kickstart 3.1 ROM used inside WHDLoad are separate.

If the profile disables joystick port 1, WSB enables keyboard joystick controls for the test. Use the arrow keys for directions and Space for the fire button.

Each run uses a copy of the slave and its sibling `data` folder. WSB discards that copy and any test saves when FS-UAE closes. For the OS3.1 2MB/2MB template, F10 returns you to the test drive’s AmigaDOS shell. Close the emulator window to return to WSB.

## Export to a USB stick

After assembling, click **Export WHDLoad Archive…** and choose a destination in the save dialog, such as **AMIGA-8GB → Games → O-Z**. The `.lha` contains the slave, its sibling `data` folder, and a Workbench project icon configured to launch WHDLoad with **PRELOAD**. WSB preserves the artwork from a matching classic Workbench tool icon in `data` when it can identify one. Otherwise it creates a floppy disk icon. Use **Show in Finder** to reveal the exported archive.

The archive uses uncompressed LHA for compatibility. When the destination is on a drive with the THEA1200 WHDLoad package, WSB also adds or refreshes the game’s launch entry in `THEA1200/whdboot/game-data/whdload_db.xml`. New entries select an A1200 setup with AGA, a 68020, and 8 MB of Fast RAM. Re-exporting under the same archive name keeps existing hardware settings and updates the checksum and slave details. On THEA1200, select the archive in **Media Access**. The WHDLoad package and Kickstart files stay on the stick outside the archive. See [THEA1200 USB setup](https://retrogames.biz/support/thea1200/whdload/).

## Command line

```sh
swift build
swift run wsb generate Examples/Blank.json Blank.s
swift run wsb build Blank.s Blank.slave /path/to/vasmm68k_mot \
  /path/to/WHDLoad/Include /path/to/NDK/Include_I
```

Use [Blank.json](Examples/Blank.json) as a starting point. All five fields are required. Memory is specified in bytes, in multiples of 4096. Base memory must be greater than zero, and expansion memory may be zero or a positive size below 2 GiB. Text uses printable Latin-1 (including © and common accented letters) with up to 255 bytes per field. The `info` field also accepts line breaks. WHDLoad adds the copyright symbol to the display, so WSB removes a leading © from the copyright field.

For the AmigaDOS template, add a `dosFiles` object with the executable filename and the `requiresAGA` boolean. See [AmigaDOS.json](Examples/AmigaDOS.json).

Generation creates a new assembly file and refuses to overwrite existing source. Edit that file to add a loader, then rerun `build` to replace the binary after successful assembly.

## Verify

Run `swift test` for the core tests. For the full host check, set the tool paths and run:

```sh
WSB_VASM=/path/to/vasmm68k_mot \
WSB_WHDLOAD_INCLUDE=/path/to/WHDLoad/Include \
WSB_NDK_INCLUDE=/path/to/NDK/Include_I \
  Scripts/check.sh
```

The script builds and tests WSB, assembles both templates, checks reproducibility for the blank example and verifies that a failed assembly preserves the previous slave.

To include the FS-UAE start and clean-exit smoke test, set the emulator paths as well. Use a working AGA profile with enough memory for the OS3.1 2MB/2MB template. The profile supplies the emulator's host ROM, and the Kickstarts directory supplies a matching Kickstart 3.1 ROM and RTB pair for WHDLoad.

```sh
WSB_FS_UAE_SMOKE=1 \
WSB_FS_UAE_BINARY=/Applications/FS-UAE.app/Contents/MacOS/fs-uae \
WSB_FS_UAE_PROFILE="$HOME/Documents/FS-UAE/Configurations/A4000.fs-uae" \
WSB_FS_UAE_KICKSTARTS=/path/to/Kickstarts \
WSB_NDK_INCLUDE=/path/to/NDK/Include_I \
  Scripts/check.sh
```

The clean-exit test verifies that an original fixture runs under KickEmu and that WHDLoad returns to the outer shell when the fixture exits. To also verify the quit key, add `WSB_FS_UAE_F10_SMOKE=1` to the command and use FS-UAE 3.1.66. This test replays a press and release through FS-UAE’s native recording format and checks that the running fixture exits with a successful WHDLoad status. Leave the test windows alone during recording so host input stays out of the replay. Set `WSB_KEEP_FS_UAE_SMOKE=1` to retain the temporary drive and emulator logs for debugging.

## License

WSB is licensed under the [MIT License](LICENSE).
