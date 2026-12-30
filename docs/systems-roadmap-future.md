# Neovim systems infrastructure — baseline and deferred work

Proposed baseline tag `nvim-systems-v1.0` on the integrated Neovim master branch. Earlier milestones are `nvim-base-v1.0` and `nvim-artifacts-v1.0`. Record the actual release only after the integrated tests pass.

## What the baseline promises

- General bookmarks and navigation stay with workspaces.nvim. Engineering workspaces use an optional version 1 .nvim-systems.json file. Discover the nearest enclosing manifest across repository boundaries.
- Inventory supports declared projects, generic projects and bounded structural discovery. Source roots are currently inside the workspace. External build directories are supported.
- Identify builds by canonical workspace root, project ID and profile ID. Persist each project's selection locally. Explicit selection takes precedence over default, then a sole candidate. Surface stale selections.
- Use systems.context.get for lightweight buffer context and systems.context.resolve for on-demand inventory and profile resolution. The active profile describes the current buffer's project.
- SystemsTarget reports candidate compilation database paths and limited Linux configuration metadata. Profile selection does not change clangd, build anything or establish which binary was booted.
- Preserve standalone Artifact Inspector use, including manual artifact and tool selection. Keep the existing scripts authoritative for building and launching.

## Next branch

Branch nvim-linux from the tested baseline. Pair Linux context with read-only source-to-build navigation. Share the existing profile resolver. Keep Linux-specific interpretation under lua/systems/linux/. Preserve SystemsTarget while extracting its Linux metadata reader. Keep Linux milestones and their detailed checklist on that branch.

## Resume after the Linux foundation merges

Start nvim-systems-advanced from updated master. First review which features the Linux work already supplied. Promote shared behavior only when a second consumer needs it.

1. **Compilation context and clangd.** Distinguish selected, available and effective databases. Check the current translation unit, paths, working directory, generated includes and fallback commands. Test stale copies, symlinks, absent entries and missing databases. Design explicit switching with appropriate client reuse or restart, preserving existing options. Do not silently present a source database as a match for a selected profile. Keep LspContext and ClangdCheck useful.
2. **Generic source/build navigation.** Open the selected build directory, inspect metadata and navigate back to the source. Handle external outputs, multiple checkouts, worktrees and ambiguous ownership. Consider explicit external source associations, with a policy for overlapping workspaces.
3. **Artifact Inspector bridge.** Resolve candidates for a selected profile, show why each matched, let the user choose when ambiguous, and pass the artifact into the existing inspector. Preserve manual inspection without a workspace. Reuse tool discovery and ELF identification. Invalidate stale results after rebuilds and profile changes.
4. **Shared robustness.** Isolate invalid profile declarations so an unrelated project can still be inspected where safe. Report inaccessible versus missing files. Test inventory limits, nested manifests, symlink aliases, duplicate IDs, stale selection state, concurrent sessions and workspace moves. Keep inventory scans out of frequent redraws. Consider a workspace-wide selection report.
5. **Toolchain evidence.** Separate configured compiler, recorded invocation, installed tools, target ABI and observed ELF metadata. Add overrides only for concrete needs. Avoid a second compiler registry.
6. **Optional execution.** Keep arbitrary scripts and builds in the user's shell for now. Later evaluate trusted explicit argv, environment and working directory, cancellation, asynchronous bounded logs, quickfix diagnostics, persistent investigation buffers and artifact invalidation. Do not execute workspace-supplied code on discovery. Defer orchestration until needed.
7. **Advanced inspector and debugging.** Track ET_REL section-relative addresses, relocations, load bias, KASLR, additional formats and debugger-assisted resolution separately. Plan GDB, QEMU, FVP and multi-image symbol contexts only after reliable artifact identity. Distinguish selected build, inspected binary and running image.

## Regression and portability checklist

- Run workspace, inventory, profile, target and all Artifact Inspector suites on the integrated commit. Smoke-test startup and standalone manual inspection. Check the staged diff and lockfile.
- Exercise an unregistered tree, standalone firmware, in-tree and external builds, multiple profiles from one source, multiple repositories of the same kind, and a workspace with no Linux project.
- Preserve the real host/guest example as one fixture. Source and host databases compared byte-identical at review time. Guest database was absent. Both Hafnium builds had their own databases. Avoid hard-coded names, architecture, output paths or build commands.
- Preserve unmodified manifests, shell scripts, current working directory and local selections during read-only inspection. Keep test state isolated.
