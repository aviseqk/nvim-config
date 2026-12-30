## Future Artifact Inspector Features to add

### 1. Relocation and relocatable object analysis
- Structured relocation entries.
- REL, RELA and relevant RELR analysis.
- Relocation type interpretation.
- Symbol and relocation relationships.
- Explicit and implicit addends.
- Relocation target sections.
- Section-relative address lookup.
- Relocation-aware disassembly.
- Undefined and externally resolved symbols.
- Kernel module (.ko) analysis.
- AArch64-specific relocation explanations.

### 2. Address-Space and Runtime Context
- Linked virtual addresses.
- ELF physical address fields.
- File offsets.
- Runtime virtual addresses.
- Runtime physical or guest physical addresses, where known.
- Explicit runtime load bias.
- PIE relocation.
- Linux KASLR translation.
- Per-section kernel module runtime addresses.
- Firmware relocation.
- Runtime PC-to-symbol resolution.
- Multiple loaded ELF images.

### 3. Raw binaries and firmware formats
Our current byte-preview support is only the foundation.

Later we can introduce:
Format	                                Proposed support
ARM64 Linux Image	                    Header fields, flags, image size and entry-related information
Raw .bin	                            Explicit architecture, endianness and load address
bl31.bin	                            Association with bl31.elf
U-Boot images	                        Format-specific metadata
TF-A FIP	                            Firmware package inventory and contained images
Hafnium and secure partition packages	Manifest and image layout information
Device Tree Blobs	                    Header and structure inspection, DTS conversion
ELF archives (.a)	                    Member lookup and inspection
Intel HEX / Motorola S-record	        Addressed binary inspection

### 4. Advanced symbol and DWARF investigation
- Inline function information.
- Compilation units.
- DWARF line tables.
- Variable and type information.
- Structure layouts and member offsets.
- Debug information stored in separate files.
- Build ID association.
- Split DWARF.
- Source path remapping.
- C++ symbol demangling.
- Function-level size analysis.
- BTF inspection for Linux kernel artifacts.
- Integration with tools such as pahole, where available.

###  5. Artifact Comparison and Build analysis (maybe)
- Compare two ELF artifacts.
- Compare symbols added or removed.
- Compare symbol sizes.
- Compare section-size changes.
- Compare loadable memory footprints.
- Compare function disassembly.
- Compare release and debug builds.
- Compare host and guest kernel artifacts.
- Compare linker map files.
- Detect artifact rebuilds and stale analysis caches.

### 6. Advanced UI and investigation tools
- Searchable segment index.
- Searchable relocation index.
- Interactive memory layout visualization.
- Section and segment relationships.
- Hexadecimal viewer with adjustable ranges.
- Disassembly syntax highlighting.
- Symbol previews.
- Multiple side-by-side reports.
- Bookmarked investigation locations.
- Named investigation sessions.
- Report export.
- Configurable output limits.
- Improved indexing performance and cancellation.
- Better handling of exceptionally large kernel symbol tables.
