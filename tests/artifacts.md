# Artifact inspection

Run from the configuration root on Linux with Neovim 0.13 and GNU readelf or llvm-readelf on PATH.

    nvim --clean --headless -l tests/artifacts.lua

This uses Neovim's own ELF executable as a fixture, temporary files and a clean runtime.
No workspace registration or plugin manager is required. The temporary directory must
allow execution of two short test helpers for the failure and cancellation cases.

## Manual verification

- Open a source file. Use :ArtifactInspect /bin/ls to open a report in a split.
  Search for /Machine: and /Entry point. Press r to read the same resolved file
  again, then q to close the split. Verify your source window is intact.
- Run :ArtifactInspect without arguments to enter a path with file completion.
  Try a kernel vmlinux and compare it with the associated arch/arm64/boot/Image.
  Only ELF files go to an external reader. Other files get a 64-byte preview.
- Run :ArtifactInspect! with an ELF file to select a reader for one report.
  Confirm the displayed path and compare with that executable's -h output.
- :SystemsContext should still work from the original source window.

## Optional reader configuration

In lua/systems/init.lua, the default require("systems.artifacts").setup() works
without options. To pin a reader and list additional choices in the picker, replace
that one call with the following, using names in PATH or trusted absolute paths.

~~~lua
require("systems.artifacts").setup({
    readelf = "readelf",
    readers = {
        "/opt/arm/bin/aarch64-none-linux-gnu-readelf",
        "llvm-readelf-19",
    },
})
~~~

A missing pinned reader produces a warning. The picker still allows other readers.
Without a pin, the first available entry in readers wins, followed by readelf,
llvm-readelf and common GNU cross-prefixed readers. The inspector does not infer
the compiler or build profile. The reader gets an argument array with -h and the
absolute file path. The external reader runs asynchronously with a 10-second
timeout. The initial filesystem checks and small header read are synchronous.

Reports are snapshots. Refresh after rebuilding. Reopen the inspector after
retargeting a symlink or changing formats. No automatic scans or file changes.

## Inspection actions

Within an ELF inspection buffer:

- `a` opens the inspection action picker.
- `r` refreshes the current action using the selected reader.
- `q` closes the report.

Available actions include ELF headers, program headers,
sections, symbols, dynamic symbols, relocations, dynamic
information, notes and architecture information.

Output is limited to 1 MiB or 20,000 lines for stdout
and 64 KiB or 2,000 lines for stderr.

Truncated reports are explicitly marked.

Run action and process lifecycle tests with:

    nvim --clean --headless -l tests/artifact_actions.lua
