# Divinity: Original Sin 2 - Definitive Edition Achievement Patcher (macOS)

[English](README.md) | [简体中文](README.zh-CN.md)

A native utility for the macOS Steam version `3.6.117.3735`. It lets the game continue awarding achievements when mods or official Gift Bags are enabled, and provides backups of the original game files and one-click restoration.

## Usage

1. Completely exit the game.
2. Select the game path.
3. Enable the patch.

## Development

```sh
swift test
./scripts/build-app.sh
```

The build output is written to `dist/Dos2Achievements.app`. It is intended only for local builds and Release publication and is not committed to source control.

## Implementation

The tool modifies two game files for the supported version:

- `Contents/Frameworks/libGameEngine.dylib`
- The `x86_64` and `x86_64h` slices of `Contents/MacOS/Divinity - Original Sin 2`

Before writing, it verifies the SHA-256 of each slice's Mach-O `__text` instruction region:

```text
Engine (x86_64): a25a580531da254e36c298eed81e30e498f9544b9b4195cc293da1968a6b0576
Main executable (x86_64): 0c4894d6481633099cf312e4a650c5d1a17e5f2b415149a1c10f0bf51b1d14fd
Main executable (x86_64h): f486fe4a1458ff58a7e3bf22371dabc5b132bd3133743bd765bd0433dabe5dd7
```

The instruction region is used instead of a whole-file hash because `codesign` rewrites the signature region without changing the game code. Both slices of the fat binary are verified separately, and patches are written to the corresponding slice positions in the fat file.

In the engine, the entry points of two functions are replaced with `xor eax, eax; ret`, forcing the game's custom-mod checks to return false:

- `ls::ModuleSettings::HasCustomMods() const`, file offset `0x0C7600`
- `ls::Module::IsModded() const`, file offset `0x0C5910`

Achievement unlocks, achievement-state queries, and progress reporting each also read the enabled module list and refuse the operation when a module other than the standard modules or `ArmorSets` is found. The patch replaces the rejection branches on these four paths in both architectures with NOP instructions so mods and official Gift Bag modules continue through the normal achievement logic:

- `x86_64`:
  - `0x73E3E5`: `75 4A`
  - `0x805982`: `75 73`
  - `0x805C52`: `75 72`
  - `0x805D93`: `0F 85 23 01 00 00`
- `x86_64h`:
  - `0x1CF61C5`: `75 4A`
  - `0x1DBD762`: `75 73`
  - `0x1DBDA32`: `75 72`
  - `0x1DBDB73`: `0F 85 23 01 00 00`

When loading an existing save, the game also carries the current active module's state into the additional-content check. Gift Bag modules persisted in an older save trigger this path. The patch also replaces the module-state conditional branch in both architectures with NOP instructions so existing saves and new games take the same permissive path:

- `x86_64`: `0x8494DE`, `75 67` → `90 90`
- `x86_64h`: `0x1E012BE`, `75 67` → `90 90`

The tool recognizes both an older patch that modified only the module-state branches and a later one that modified only the four module allowlist branches. Both are reported as "Patch incomplete, ready to complete"; clicking the button applies the complete patch described above.

Before first applying the patch, the original game files are stored in:

```text
~/Library/Application Support/Dos2Achievements/Backups/
```

Some nested dynamic libraries bundled with the game fail native signature validation on current macOS versions. After writing the patch, the tool therefore re-signs the modified game files, recursively re-signs the entire game `.app` bundle, and performs strict signature verification. If signing or verification fails for any file, the tool rolls back every byte written.

Restoration writes back the original game files, but current macOS still recursively re-signs the bundle, so whole-file hashes will not match the original Steam installation. The tool uses each slice's `__text` fingerprint to identify the version and determine whether the state is original, partially patched, or fully patched.

## Limitations

- Supports only the macOS Steam version `3.6.117.3735`; other versions are rejected.
- After a Steam game update, the engine and main executable return to their original state. If the version changes, the branch offsets and instruction-region fingerprints must be verified again.
- The tool restores local achievement eligibility checks. The Steam client must still be signed in and able to sync stats normally.
- Quit the game before restoring so an in-use dynamic library is not replaced.

## License

Released under the [MIT License](LICENSE).
