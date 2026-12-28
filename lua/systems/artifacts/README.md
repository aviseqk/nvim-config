## Project Architecture, Source Code Management and File Organization

```md
└── artifacts/
    ├── init.lua
    ├── artifact.lua
    ├── tools.lua
    ├── runner.lua
    ├── actions.lua
    ├── session.lua
    └── ui/
        ├── init.lua
        ├── layout.lua
        ├── navigation.lua
        ├── report.lua
        └── picker.lua       

```

### The separation of responsibilities are as follows:
- [artifact.lua] - Artifact identification and metadata
- [tools.lua] - Discover and select installed tools
- [runner.lua] - Asynchronous subprocess execution and output limits
- [actions.lua] - Available inspection operations and argument construction
- [session.lua] - Current artifact, action, reader, running process, and results' state
- [ui/layout.lua] - Tabs, windows and scratch buffers
- [ui/navigation.lua] - Inspection action sidebar
- [ui/report.lua] - Format and highlight inspection results
- [ui/picker.lua] - Floating selection dialogs
- [ui/init.lua] - Coordinate the interface and its mappings


### The resolution order for foreign-architecture-sensitive tools is:
1. Explicitly configured executable
2. Matching cross-compilation toolchain executable
3. LLVM executable
4. Native GNU (Host Machine) executable only as a manually selected fallback
