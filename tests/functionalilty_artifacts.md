# Artifact inspection - v0.1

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

# v0.2 - Function navigation for features of the inspector [GPT]

# **Phase 5 — Connected Artifact Analysis: Functional Validation**

Once all five automated test suites pass, perform the following manual tests. These cover the complete connected analysis workflow using your actual bare-metal, firmware and Linux kernel artifacts.

## **1. Key mapping reference**

| Key                | Navigation pane         | Report pane                                |
| ------------------ | ----------------------- | ------------------------------------------ |
| `Enter`            | Execute selected action | Analyze selected output row or open source |
| `a`                | —                       | Focus navigation pane                      |
| `Tab`              | Focus report            | Focus navigation                           |
| `t`                | Choose tool executable  | Choose tool executable                     |
| `r`                | Refresh inspection      | Refresh inspection                         |
| `q`                | Close inspector         | Close inspector                            |
| `/`, `*`, `n`, `N` | Search                  | Search report output                       |
| `Esc`              | Cancel floating picker  | Cancel floating picker                     |

## **Test A — Manual symbol and address-range disassembly**

Open your Axiom artifact:

```vim
:ArtifactInspect ~/BaremetalCodebase/axiom-aarch64/build/axiom.elf
```

Press `a` to focus the navigation pane.

The Disassembly group should now contain:

```plaintext
DISASSEMBLY
    Executable Sections
    All Sections
    Disassemble section
    Disassemble symbol
    Disassemble address range
```

### **A.1 Specific symbol disassembly**

Select `Disassemble symbol` and enter:

```plaintext
console_putc
```

Expected report:

```plaintext
Tool: objdump
Action: Disassemble symbol
Arguments: -d
Input: console_putc
Exit: 0   Signal: 0
```

With your GNU cross-toolchain, the command should contain:

```bash
-d --disassemble=console_putc
```

The resulting report should contain the disassembly associated with that symbol, rather than the entire executable.

### **A.2 Switch from GNU to LLVM**

While viewing the same report, press `t`.

Select:

```plaintext
/usr/bin/llvm-objdump
```

The inspector should:

- Retain `console_putc` as the input.
- Detect LLVM automatically.
- Execute the appropriate LLVM command.
- Display its disassembly.

The command should now contain:

```bash
-d --disassemble-symbols=console_putc
```

You should not have to enter the symbol name again.

Switch back to your GNU cross-toolchain and verify the original command syntax is restored.

### **A.3 Manual address-range disassembly**

Select:

```plaintext
Disassemble address range
```

Enter:

```plaintext
0x20c 0x230
```

Expected arguments:

```bash
-d --start-address=0x20c --stop-address=0x230
```

The stop address is exclusive.

These addresses correspond to your previously inspected Axiom build. If you have rebuilt it, verify the current addresses first through `All symbols (by address)`.

## **Test B — Connected&#x20;**`nm`**&#x20;to&#x20;**`objdump`**&#x20;analysis**

Continue using `axiom.elf`.

Select:

```plaintext
SYMBOLS
    All symbols (by address)
```

Search:

```vim
/console_putc
```

You should find an actual symbol row resembling:

```plaintext
000000000000020c T console_putc
```

Place the cursor on that row and press `Enter`.

Expected floating picker (illustrative)

### **Analyze console_putc**

Disassemble by name: console_putc

Disassemble 64-byte window: 0x20c 0x24c

Address to source: 0x000000000000020c

Select `Disassemble by name: console_putc`.

Expected behavior:

- The inspector automatically switches to `objdump`.
- The symbol name is supplied automatically.
- There is no additional input prompt.
- The navigation indicator moves to `Disassemble symbol`.
- The report shows the selected function's disassembly.

Also verify the provenance entry:

```plaintext
From: nm_all | console_putc @ 0x000000000000020c
```

Repeat the test, but cancel the floating picker using `Esc`. The original symbol report should remain unchanged.

## **Test C — Symbol-size-aware disassembly**

Select:

```plaintext
SYMBOLS
    Symbols by size
```

Search again:

```vim
/console_putc
```

If the symbol has recorded size information, you should find a row containing:

```plaintext
Address             Size                Type Name
000000000000020c    0000000000000024    T    console_putc
```

The size shown here is illustrative; use the actual value in your artifact.

Press `Enter`.

The inspector should now offer:

```plaintext
Disassemble symbol range: 0x... 0x...
Disassemble by name: console_putc
Address to source: 0x...
```

Select `Disassemble symbol range`.

Verify that the generated command uses:

```plaintext
Start address = Symbol address
Stop address  = Symbol address + Symbol size
```

For example:

```plaintext
Start: 0x20c
Size:  0x24
Stop:  0x230
```

The provenance should be:

```plaintext
From: nm_sizes | console_putc @ 0x000000000000020c
```

**Why this matters:** we can now inspect a particular symbol occurrence using its address and size, without relying exclusively on its name. That is especially useful when multiple local symbols share the same name.

If a valid nonzero size is unavailable, our inspector instead offers a clearly labelled 64-byte inspection window.

## **Test D — Connected&#x20;**`readelf`**&#x20;to&#x20;**`objdump`**&#x20;analysis**

Select:

```plaintext
SYMBOLS
    Symbol table
```

Search:

```vim
/console_putc
```

Find a symbol-table row resembling:

```plaintext
Num: Value             Size Type Bind ...
...  000000000000020c  ...  FUNC ... console_putc
```

Press `Enter`.

Select either:

- `Disassemble symbol range`, when available.
- `Disassemble by name: console_putc`.

The inspector should automatically transfer the appropriate information from `readelf` to `objdump`.

Expected provenance:

```plaintext
From: symbols | console_putc @ 0x...
```

This confirms that connected analysis is not tied exclusively to `nm`.

Both `readelf` and `nm` can produce information consumed by other tool families.

## **Test E — Connected&#x20;**`objdump`**&#x20;to&#x20;**`addr2line`**&#x20;analysis**

Open your TF-A BL31 artifact:

```vim
:ArtifactInspect ~/FFA/workspaces/kvm-ffa-guest-relay/out/tf-a/fvp/debug/bl31/bl31.elf
```

Select `Disassemble symbol`.

Enter:

```plaintext
bl31_entrypoint
```

You previously obtained instructions resembling:

```asm
0000000004003000 <bl31_entrypoint>:
 4003000: d50324df    bti jc
 4003004: aa0003f4    mov x20, x0
 4003008: aa0103f5    mov x21, x1
```

Place your cursor on an individual instruction, for example the instruction at `0x4003004`.

Press `Enter`.

The picker should offer:

```plaintext
Analyze 0x4003004

Disassemble 64-byte window: 0x4003004 ...
Address to source: 0x4003004
```

Select `Address to source`.

Expected:

```plaintext
Tool: addr2line
Action: Address to source
Input: 0x4003004
From: disasm_symbol | address @ 0x4003004
```

The instruction address should be transferred automatically.

If the artifact contains suitable DWARF information, you should obtain a source filename and line number.

If it does not, output such as the following is valid:

```plaintext
bl31_entrypoint
??:?
```

This is not an inspector failure.

## **Test F — Complete connected analysis and source navigation**

This is the most important end-to-end test.

### **F.1 Create a known executable with DWARF information**

From your terminal:

```bash
fixture_dir=$(mktemp -d)

cat > "$fixture_dir/fixture.c" <<'EOF'
int fixture_probe(void)
{
    return 42;
}

int main(void)
{
    return fixture_probe();
}
EOF

cc -g -O0 \
    -o "$fixture_dir/fixture.elf" \
    "$fixture_dir/fixture.c"

echo "$fixture_dir/fixture.elf"
```

Keep this terminal and temporary directory around because we will use them again in Test I.

### **F.2 Inspect the fixture**

Inside Neovim:

```vim
:ArtifactInspect
```

Enter the absolute ELF path printed by the previous command.

### **F.3 Perform the complete analysis chain**

1. **Symbol discovery**

   Select `Symbols by size` and search for `fixture_probe`.
2. **Symbol-to-disassembly connection**

   Press `Enter` on the symbol row and select `Disassemble symbol range`.
3. **Instruction-to-source connection**

   Select an actual instruction in the report, press `Enter`, and choose `Address to source`.
4. **Source resolution**

   Verify that the report contains an absolute filename and line number, such as `fixture.c:3`.
5. **Source navigation**

   Place the cursor on that filename-and-line-number row and press `Enter`.
6. **Original source file**

   Neovim should open `fixture.c` in a new tab at the corresponding source line.

Use:

```vim
:tabclose
```

to return to the inspector.

The inspector's report should remain intact.

This validates our entire connected analysis pipeline:

```plaintext
nm → objdump → addr2line → source file
```

Repeat using LLVM implementations where available.

## **Test G — Linux kernel high-address analysis**

Open the host kernel:

```vim
:ArtifactInspect ~/FFA/workspaces/kvm-ffa-guest-relay/out/linux/host/vmlinux
```

### **G.1 Targeted kernel function disassembly**

Select `Disassemble symbol`.

Try:

```plaintext
primary_entry
```

Or, if present in your kernel build:

```plaintext
__kvm_nvhe___kvm_hyp_init
```

Previously, we had to generate an enormous disassembly report and search through it. Now we can directly inspect a specific kernel function.

### **G.2 High virtual address range**

Select `Disassemble address range`.

Enter:

```plaintext
0xffff800080000000 0xffff800080000040
```

Verify that the displayed command preserves both addresses exactly:

```bash
--start-address=0xffff800080000000
--stop-address=0xffff800080000040
```

You should receive a focused 64-byte disassembly window.

### **G.3 Follow an instruction**

Place your cursor on any displayed instruction address.

Press `Enter` and choose `Address to source`.

Verify:

- The original 64-bit address is preserved.
- The appropriate cross-toolchain `addr2line` or LLVM executable is selected.
- The command receives the correct ELF path and address.
- The resulting source information is displayed, if available.

Remember that these are **linked ELF addresses**, not necessarily runtime addresses after KASLR relocation.

## **Test H — Exact 64-bit address arithmetic**

These tests independently verify our new `analysis.lua` module.

### **H.1 Addition across a hexadecimal boundary**

```vim
:lua vim.print(require("systems.artifacts.analysis").add("0xffff8000800000ff", "1"))
```

Expected:

```plaintext
0xffff800080000100
```

### **H.2 Unsigned 64-bit overflow**

```vim
:lua vim.print(require("systems.artifacts.analysis").add("0xffffffffffffffff", "1"))
```

Expected:

```plaintext
nil
```

### **H.3 Valid high-address range**

```vim
:lua vim.print(require("systems.artifacts.analysis").range("0xffff800080000000 0xffff800080000004"))
```

Expected:

```plaintext
0xffff800080000000 0xffff800080000004
```

### **H.4 Reversed address range**

```vim
:lua vim.print(require("systems.artifacts.analysis").range("0x230 0x20c"))
```

Expected rejection:

```plaintext
nil
Enter START STOP in hex, with START < STOP
```

### **H.5 Equal addresses with different padding**

```vim
:lua vim.print(require("systems.artifacts.analysis").range("0x10 0000000000000010"))
```

Expected rejection.

Although the strings have different lengths, they represent the same numerical address.

## **Test I — Stale artifact protection**

Use the disposable fixture from Test F, not one of your actual firmware artifacts.

1. Inspect `fixture.elf`.
2. Select `All symbols (by address)`.
3. Find `fixture_probe`.
4. Press `Enter` to open the connected analysis picker.
5. Leave the picker open.
6. From the original terminal, rebuild the executable:

```bash
cc -g -O0 \
    -o "$fixture_dir/fixture.elf" \
    "$fixture_dir/fixture.c"
```

7\. Return to the picker and select `Address to source`.

Expected notification:

```plaintext
Artifact changed. Select a fresh symbol or address from a new report.
```

The inspector must not execute an address captured from an earlier build.

Refresh the original symbol report using `r`, locate the freshly generated symbol row and repeat the operation.

It should now work.

This is especially important in your kernel and firmware workflow, where you frequently rebuild artifacts while Neovim remains open.

r this, we can move on to **inspection history, back/forward navigation and searchable symbol indexes**, which will make the connected analysis workflow particularly useful when investigating larger Linux kernel and firmware binaries.


# v0.3 - Fnctional validation with seartch index now [GPT}

11. Functional validation with your actual artifacts
Test A — Search the inspection actions
Open:
:ArtifactInspect /usr/bin/ls


Press:
ga


A search popup should open with an editable search field and a list of available actions.

Try entering:
readelf


Then clear it and enter:
symbol


Then:
disassemble


Navigate using Ctrl-j and Ctrl-k, or the arrow keys.

Choose an action using Enter.

The corresponding report should appear in the main inspector, and our history count should increase normally.

Also open the popup and press Esc.

The previous report and its history must remain unchanged.
Test B — Section discovery
Using the same ELF, press:
gS


Search for:
.text


You should obtain a result resembling:
.text | [15] PROGBITS AX VA=0x... off=0x... size=0x...


Select it.

You should be presented with:
Hex dump section: .text
Disassemble section: .text


Select disassembly.

Then use Ctrl-o to return to the previous report.

Repeat for:
.rodata


You should get the hexadecimal-dump action.

Also test:
.bss


A normal .bss section has NOBITS type, so we should not offer a file-backed hexadecimal dump for it.
Test C — Your Axiom firmware
Open:
:ArtifactInspect ~/BaremetalCodebase/axiom-aarch64/build/axiom.elf


Press gs.

Search:
console


You should discover entries such as:
console_init
console_putc
console_puts
console_put_hex64


Try refining the query:
console FUNC


Select console_putc.

Choose the symbol-range disassembly or named disassembly action.

Our existing objdump operations should execute normally.

Check that the report includes provenance resembling:
From: symbol_index | console_putc @ 0x000000000000020c


From there, you can continue following individual instructions into addr2line and navigate backwards through the resulting inspection reports.
Test D — Linux kernel symbol discovery
This is the most important real-world test for this phase.
:ArtifactInspect ~/FFA/workspaces/kvm-ffa-guest-relay/out/linux/host/vmlinux


Press gs.

The first time, expect an indexing notification and a possible short delay while readelf runs and we construct the index.

Search:
virtio_check_driver_offered_feature


Select the symbol and disassemble its range.

Then follow an instruction to its source location.

You should be able to reproduce your earlier successful investigation of linux/drivers/virtio/virtio.c, but this time without first generating a symbol-table report or manually supplying a symbol name.

Repeat with:
kernel_init


And:
__kvm_nvhe___kvm_hyp_init


The latter will depend on whether the symbol exists in your particular kernel build.
Test E — Searching using metadata
While inspecting the kernel, try queries such as:
kvm FUNC


virtio GLOBAL


ffa FUNC


kvm LOCAL


Try searching for a known linked virtual address as well.

You should see the match count adjust as you refine the query.
Test F — Index caching
Close the symbol search popup and invoke gs again.

The second invocation should use the existing cached index, assuming:
- The artifact has not changed.
- The same readelf executable is selected.
- The inspector session remains open.
It should not need to regenerate the complete symbol table again.
Test G — GNU and LLVM readers
Return to an ELF structure report, such as the ELF header.

Press t and select:
/usr/bin/llvm-readelf


Invoke gs again.

The index should be regenerated using the LLVM reader rather than reusing the cached GNU result.

Test a known symbol and follow it into disassembly.

The selected objdump executable remains independently configurable, just as before.
Test H — History
Create this investigation:
ELF header
    ↓
gs — Find kernel_init
    ↓
Disassemble symbol
    ↓
Address to source


Navigate back using Ctrl-o or [h.

Then navigate forward using ]h.

The search popup itself should not be part of this report history. You should move directly between the completed inspections.

## v 0.4 - Functional Tests with static ELF concepts [GPT]

14. Functional validation with your real artifacts
This is the part I want you to spend some time on, because it will also help you understand the ELF concepts we have just implemented.
Test A — Axiom bare-metal ELF
Start with your smaller executable:
:ArtifactInspect ~/BaremetalCodebase/axiom-aarch64/build/axiom.elf


Press gS and search for:
.text


Select it, then choose:
Section details: .text


You should obtain:
- Section index.
- Section type.
- Section flags.
- Alignment.
- Linked address range.
- File offset.
- File-backed range.
- Containing loadable segment, if applicable.
Select the containing segment row using Enter.

Compare its information with:
readelf -lW ~/BaremetalCodebase/axiom-aarch64/build/axiom.elf


Try navigating backward with [h.
What you are validating
The inspector is establishing a relationship between two different ELF tables, rather than just displaying them independently.
Test B — Inspect .bss
Press gS and search for:
.bss


Choose Section details.

Expected information includes:
NOBITS: no stored section contents.


You should not be offered a direct file-byte dump of .bss itself.

Follow:
List symbols in section


Look for your linker-defined symbols and uninitialized variables.

For example, from your earlier symbol-table output:
test_bss
__bss_start
__bss_end


Exact results depend on the current artifact and whether each symbol is associated with that section.

Now press:
gL


Search for:
test_bss


You can investigate the symbol using our existing symbol operations and the new linked-address operation.

This is particularly interesting alongside Axiom's startup code that clears .bss.
Test C — Inspect a TF-A entry point
:ArtifactInspect ~/FFA/workspaces/kvm-ffa-guest-relay/out/tf-a/fvp/debug/bl31/bl31.elf


Press gs and search for:
bl31_entrypoint


Choose:
Inspect linked address


From your earlier inspection, its address was:
0x04003000


Verify the current address rather than assuming it has remained unchanged after subsequent builds.

Your report should identify the relevant:
- Segment.
- Section.
- File offset.
- Nearest symbol.
Follow the file offset
On the line:
Mapped file offset: ...


press Enter.

You should now have a reverse mapping report showing the corresponding linked virtual address.

Follow the mapped linked-address row again.

This validates the round trip.
Linked VA
    ↓
ELF file offset
    ↓
Linked VA


Both linked-address values should be numerically identical.
Test D — Inspect the machine-code bytes
While still investigating bl31_entrypoint, select:
Inspect file bytes:


You should receive a report similar to:
File offsets (unrelocated bytes):

0x000000000000....  df 24 03 d5 ... |.$..|


Compare these bytes with the earlier disassembly you obtained:
4003000:    d50324df    bti jc


On little-endian AArch64, the 32-bit instruction word:
0xd50324df


appears in ascending byte-address order as:
df 24 03 d5


This is a useful practical connection between:
ELF file bytes
    ↓
Instruction encoding
    ↓
AArch64 disassembly


If the artifact has been rebuilt, the instruction encoding may differ. Compare against the current disassembly.
Test E — Linux kernel high-address inspection
:ArtifactInspect ~/FFA/workspaces/kvm-ffa-guest-relay/out/linux/host/vmlinux


Press gs.

Search for:
kernel_init


Choose:
Inspect linked address


Previously, your symbol began at:
0xffff800081139100


You can also select the Linked address lookup action directly and enter an instruction address from your earlier report:
0xffff800081139108


Assuming you are inspecting the same build, the nearest-symbol information should show:
kernel_init + 0x0000000000000008


Follow:
Disassemble address window


Then select an instruction and use the existing Address to source operation.

You should be able to reproduce the source investigation you previously performed in linux/init/main.c.

This validates the entire interconnected pipeline at a genuine high AArch64 kernel virtual address.
Test F — Linux kernel memory footprint
From the same vmlinux session, press ga.

Search for:
Loadable memory overview


You should obtain a report listing the loadable segments and aggregate sizes:
Segment [...] LOAD ...
  VA [...] file=... mem=...

Sum of PT_LOAD file sizes: ...
Sum of PT_LOAD memory sizes: ...
Sum of zero-fill tails: ...


Compare those fields against:
readelf -lW \
    ~/FFA/workspaces/kvm-ffa-guest-relay/out/linux/host/vmlinux


And compare the ELF file size against:
stat -c '%s' \
    ~/FFA/workspaces/kvm-ffa-guest-relay/out/linux/host/vmlinux


These values need not match.

Your vmlinux contains substantial debugging and symbol information that contributes to its disk size without necessarily contributing to its loadable memory image.

Also remember that our aggregate segment sums are not a measurement of runtime physical memory consumption or RSS, especially in the presence of overlapping segments, alignment padding and additional runtime allocations.
Test G — Non-allocated debugging information
Still in the kernel inspector, press gS.

Search for:
.debug_info


Choose Section details.

Expected behavior:
- It has a file offset and stored contents.
- You can inspect its file bytes.
- It is not treated as an ordinary linked virtual-address range.
- It should not be assigned to a normal PT_LOAD mapping merely because its size or address resembles another section.
This is an important negative test.
Test H — Search within a kernel section
Press gS.

Select:
.text


Open Section details.

Press:
gL


Search for:
virtio_check_driver_offered_feature


Assuming that symbol is associated with the section you selected in your current build, it should appear.

The search should exclude symbols belonging to other sections.

This search uses the complete available structured symbol index, even though the ordinary Symbols in section report displays a maximum of 2,000 matching entries.
Test I — GNU and LLVM reader switching
While displaying a section, segment or linked-address report:
1. Press t.
2. Select /usr/bin/llvm-readelf.
3. Compare the resulting structural relationships.
4. Navigate to a different report.
5. Return using [h.
The numerical address relationships should agree between readers.

There may be small differences in the display of section flags, symbol names or metadata formatting.
Test J — Relocatable ELF object
This is a particularly important test for kernel module development.

Open one of the .o artifacts from your kernel build, for example:
:ArtifactInspect ~/FFA/workspaces/kvm-ffa-guest-relay/out/linux/host/drivers/virtio/virtio.o


Adjust the path if your build layout differs.

Inspect .text through gS.

You should still be able to:
- Inspect section metadata.
- List and search section symbols.
- Inspect file-backed section bytes.
- Disassemble a section.
- Look up file offsets.
However, the Linked address lookup operation should reject an ordinary VA translation because the artifact is ET_REL.
Why this matters
When you inspect a relocatable object, a symbol value may be an offset relative to its section rather than a final linked virtual address.

Consider:
.text         symbol value = 0x20
.text.init    symbol value = 0x20


Those could describe entirely different locations.

An address of 0x20 by itself is insufficient to distinguish them.

This will become particularly relevant when we introduce Linux kernel module inspection and relocation-aware debugging.
