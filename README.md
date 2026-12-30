# my-nixpkgs

A personal Nix flake containing packages not yet available in nixpkgs. The goal is to iterate quickly here and upstream packages to nixpkgs when they're stable and broadly useful.

## Packages

| Name                     | Description                                                                                |
|--------------------------|--------------------------------------------------------------------------------------------|
| `actual-cli`             | Command-line interface for Actual Budget (binary: `actual`)                                |
| `deadbranch`             | CLI tool for safely cleaning up stale git branches                                         |
| `ds4`                    | DeepSeek V4 Flash local inference engine (Metal on macOS, ROCm on Linux)                   |
| `fastmail`               | CLI for Fastmail email, calendars, events, and todos via JMAP and CalDAV                   |
| `fastmail-cli`           | Command-line interface for Fastmail using JMAP (binary: `fm`)                              |
| `fastmail-rules-cli`     | CLI for managing Fastmail mail rules and Sieve scripts via JMAP (binary: `fastmail-sieve`) |
| `freecad-mcp`            | MCP server for creating, editing, and inspecting FreeCAD models from an LLM                |
| `freecad-weekly`         | FreeCAD pre-release builds (RC and weekly), wrapped from the official AppImage             |
| `godot-dev`              | Godot game engine development/beta/RC builds (pre-built binary)                            |
| `godot-dev-mono`         | Godot game engine development/beta/RC builds with C#/.NET support (pre-built binary)       |
| `h3c`                    | MiniMax H3 text-to-video/audio inference engine (Metal, aarch64-darwin only, binary: `h3`) |
| `msty-studio`            | Desktop application for running and managing local AI models                               |
| `orion-browser`          | Web browser built by Kagi, using WebKitGTK (early beta, x86_64-linux only)                 |
| `osxphotos`              | Export photos and metadata from Apple Photos libraries, and query them                     |
| `strix-llama-cpp-rocm`   | llama.cpp fork optimized for AMD Strix Halo — ROCm variant (Linux x86_64 only)             |
| `strix-llama-cpp-vulkan` | llama.cpp fork optimized for AMD Strix Halo — Vulkan variant (Linux x86_64 only)           |
| `textgen`                | Local LLM inference UI — CPU default (Linux x86_64) or ARM64 (macOS)                       |
| `textgen-rocm`           | Local LLM inference UI — ROCm variant (Linux x86_64 only)                                  |
| `textgen-vulkan`         | Local LLM inference UI — Vulkan variant (Linux x86_64 only)                                |
| `truenas-mcp`            | MCP server for monitoring and managing a TrueNAS system via an LLM                         |
| `unsloth-desktop`        | Native desktop app for running and training LLMs and diffusion models locally              |
| `vibe`                   | Easy Linux virtual machine on macOS to sandbox LLM agents (aarch64-darwin only)            |
| `whispering`             | Local-first speech-to-text: press shortcut, speak, get text (open source)                  |
| `wyoming-openai`         | Wyoming protocol proxy to OpenAI-compatible speech-to-text and text-to-speech APIs         |

## Common tasks

### List available packages

```
nix flake show
```

### Build a package

```
nix build .#freecad-weekly
```

The result is linked to `./result` in the repo root.

### Run a package without installing it

```
nix run .#freecad-weekly
```

### Install a package into your profile

```
nix profile install .#freecad-weekly
```

### Use a package in a NixOS configuration

Add this flake as an input and reference the package in your configuration:

```nix
# flake.nix (your system flake)
inputs.my-nixpkgs.url = "github:youruser/my-nixpkgs";

# configuration.nix (or wherever you declare packages)
environment.systemPackages = [
  inputs.my-nixpkgs.packages.${pkgs.system}.freecad-weekly
];
```

### Update a package to its latest release

Each package that tracks a moving upstream target has a corresponding update app.

**actual-cli** tracks the latest stable version of `@actual-app/cli` published to the
[npm registry](https://www.npmjs.com/package/@actual-app/cli). Because the published
tarball ships a bundled build output and no lockfile, the updater regenerates a
production `package-lock.json`, then prefetches the source and `npmDepsHash` values
and rewrites both `pkgs/actual-cli/default.nix` and `pkgs/actual-cli/package-lock.json`.
Run the following from the repo root:

```
nix run .#update-actual-cli
```

This installs dependencies into a throwaway directory using the same default `nodejs` npm
that the build uses, so the regenerated lockfile matches what `fetchNpmDeps` resolves
at build time and future updates stay minimal diffs.

**freecad-mcp** packages [neka-nat/freecad-mcp](https://github.com/neka-nat/freecad-mcp), built from source at its `v*` tags. The project has two halves: the `freecad-mcp` MCP server, which an MCP client launches over standard input/output, and an addon that runs inside FreeCAD and serves the XML-RPC endpoint the server talks to. FreeCAD only loads addons from its user data directory, so the package ships the addon at `share/freecad-mcp/FreeCADMCP` for you to link into FreeCAD's `Mod` directory (for example `~/.local/share/FreeCAD/v1-1/Mod/FreeCADMCP`). Linking it from the same package keeps the addon and server versions in step, which upstream checks on connection. To update to the latest release:

```
nix run .#update-freecad-mcp
```

This uses `nix-update` under the hood and rewrites the `version` and `src.hash` fields in `pkgs/freecad-mcp/default.nix`. Upstream sets minimum versions on its dependencies as security floors, and the build fails if the locked nixpkgs does not meet them. When that happens, update the nixpkgs lock rather than relaxing the requirement.

**freecad-weekly** tracks FreeCAD `weekly-YYYY.MM.DD` release tags. To update to the
latest weekly build, run the following from the repo root:

```
nix run .#update-freecad-weekly
```

This uses `nix-update` under the hood. It queries the FreeCAD GitHub releases API,
finds the newest `weekly-*` tag, and rewrites the `version` and `hash` fields in
`pkgs/freecad-weekly/default.nix` automatically.

> **Note:** While FreeCAD is still in the RC phase (before 1.1 stable ships), weekly
> builds may not exist yet. To bump between RC versions, run `nix-update` directly
> without the version filter:
>
> ```
> nix-update --flake freecad-weekly
> ```

**fastmail** tracks GitHub release tags from the [shareup/fastmail repository](https://github.com/shareup/fastmail).
To update to the latest release:

```
nix run .#update-fastmail
```

This uses `nix-update` under the hood. It queries the GitHub releases API,
finds the newest tag, and rewrites the `version`, `src.hash`, and `vendorHash` fields in
`pkgs/fastmail/default.nix` automatically.

**fastmail-cli** tracks GitHub release tags from the [vicyap/fastmail-cli repository](https://github.com/vicyap/fastmail-cli).
To update to the latest release:

```
nix run .#update-fastmail-cli
```

This uses `nix-update` under the hood. It queries the GitHub releases API,
finds the newest `v*` tag, and rewrites the `version`, `src.hash`, and `vendorHash` fields
in `pkgs/fastmail-cli/default.nix` automatically.

The derivation also installs shell completions (bash, zsh, fish), man pages, and agent skills
(`.agents/skills/fastmail/`) to `$out/share/fastmail-cli/`.

**fastmail-rules-cli** tracks the latest commit on `main` from the
[dvcrn/fastmail-rules-cli repository](https://github.com/dvcrn/fastmail-rules-cli).
The project has no releases yet, so the pinned commit serves as the version.
To update to the latest commit:

```
nix run .#update-fastmail-rules-cli
```

This queries the GitHub branches API, determines the current HEAD SHA and date,
prefetches source and vendor hashes, and rewrites `pkgs/fastmail-rules-cli/default.nix`.

**deadbranch** tracks GitHub release tags from the [deadbranch repository](https://github.com/armgabrielyan/deadbranch).
To update to the latest release:

```
nix run .#update-deadbranch
```

This uses `nix-update` under the hood. It queries the deadbranch GitHub releases API,
finds the newest `v*` tag, and rewrites the `version` and `hash` fields in
`pkgs/deadbranch/default.nix` automatically.

**ds4** tracks the latest commit on `main` branch from the [ds4 GitHub repository](https://github.com/antirez/ds4).

Builds five binaries (ds4, ds4-server, ds4-agent, ds4-bench, ds4-eval) from the upstream ds4 repository. On aarch64-darwin they use the Metal backend; on x86_64-linux they use the ROCm backend via upstream's `strix-halo` make target, compiled for Strix Halo (gfx1151) by default. The project has no releases yet, so the pinned commit serves as the version.

On macOS, a compat header bridges the gap between nixpkgs' macOS SDK 14.4 and the macOS 15.0 Metal APIs used by ds4 (MTLResidencySetDescriptor, MTLMathModeSafe, missing protocol selectors). Metal shader source files are shipped in $out/share/ds4/metal/ with wrapper scripts that set the working directory so the engine finds them at runtime.

On Linux, the ROCm toolchain and libraries (HIP, hipBLAS, hipBLASLt, rocBLAS, rocWMMA, hipCUB) come from nixpkgs' `rocmPackages`. Because hipcc drives ROCm's own clang rather than the nixpkgs-wrapped compiler, the derivation passes include paths, library paths, and an rpath explicitly. The GPU target can be changed with the `rocmArch` argument (e.g. `pkgs.callPackage ./pkgs/ds4 { rocmArch = "gfx1100"; }`), though upstream only tests gfx1151.

To update to the latest commit:

```
nix run .#update-ds4
```

This queries the GitHub branches API, determines the current HEAD SHA and date,
prefetches the source tarball hash, and rewrites `pkgs/ds4/default.nix`.

**h3c** packages [antirez/h3.c](https://github.com/antirez/h3.c) (upstream project name "h3-metal"), a native MiniMax-H3 text-to-video/audio inference engine for Apple Silicon. It tracks the latest commit on `main`, aarch64-darwin only. The project has no releases yet, so the pinned commit serves as the version.

Two sets of compat headers bridge the gap between nixpkgs' macOS SDK 14.4 and newer Metal / MetalPerformanceShadersGraph APIs used by h3.c: `MTLCompileOptions.mathMode` and `MTLGPUFamilyMetal4` (SDK 15.0/26.0), and MPSGraph's scaled-dot-product-attention selectors (SDK 15.0). Upstream's own `@available` and `respondsToSelector:` guards mean the stubs are never exercised on systems that lack the real symbols. Separately, the tokenizer needs ICU's `unicode/uchar.h` and links against Apple's private `-licucore`, neither of which nixpkgs' apple-sdk provides; the derivation substitutes nixpkgs' own `icu4c` instead. The Metal shader source (`h3_shaders.metal`) is loaded from the process's working directory at runtime, so it's shipped in `$out/share/h3c/` with a wrapper script that sets the working directory before exec'ing the binary. `ffmpeg`/`ffprobe`, invoked by name via `PATH` lookup for media I/O, are prepended to the wrapper's `PATH`.

To update to the latest commit:

```
nix run .#update-h3c
```

This queries the GitHub branches API, determines the current HEAD SHA and date,
prefetches the source tarball hash, and rewrites `pkgs/h3c/default.nix`.

**godot-dev** and **godot-dev-mono** track pre-release builds from the
[godot-builds](https://github.com/godotengine/godot-builds) GitHub repository.
To update to the latest dev/beta/RC snapshot:

```
nix run .#update-godot-dev
```

This queries the GitHub releases API for the newest `dev`, `beta`, or `rc` tag across
all development cycles, so it follows the dev -> beta -> rc progression within a cycle
and the jump to the next cycle (e.g., `4.8-rc3` -> `4.9-dev1`) without manual edits. It
prefetches fresh hashes for the standard and mono variants on Linux x86_64 and on macOS
arm64 and x86_64, and rewrites `pkgs/godot-dev/default.nix`.

**osxphotos** packages [RhetTbull/osxphotos](https://github.com/RhetTbull/osxphotos), built from the source distribution on PyPI because the GitHub repository carries gigabytes of test photo libraries. nixpkgs has osxphotos as a Python module, but marks it broken on macOS because it lacks the macOS-only libraries needed there. This derivation supplies them: the author's companion libraries and the missing PyObjC framework bindings. On Linux it can query and export from a copied Photos library, while features that drive the Photos app are macOS only. ExifTool is included for options such as `--exiftool`, but one already on `PATH` takes precedence.

The `osxphotos install` and `osxphotos uninstall` commands do not work, because they use pip to modify the installation, which Nix does not allow.

To update to the latest release:

```
nix run .#update-osxphotos
```

This uses `nix-update` under the hood and rewrites the `version` and `src.hash` fields in `pkgs/osxphotos/default.nix`. The companion libraries are pinned in the same file and are not updated, so the build fails if a new release needs newer ones. The derivation also applies the upstream fix for CVE-2026-151931, which was merged after 0.78.3. When a release includes it, the patch no longer applies and should be removed.

**strix-llama-cpp-vulkan** and **strix-llama-cpp-rocm** build [halo-box/strix-llama.cpp](https://github.com/halo-box/strix-llama.cpp), a llama.cpp fork tuned for AMD Strix Halo (gfx1151), from source. The fork recommends the Vulkan (RADV) backend as the default on this hardware. The ROCm variant compiles its HIP kernels for gfx1151 only (override with the `rocmGpuTargets` argument), and its executables default `HIP_LAUNCH_BLOCKING=1` because the fork's HIP path needs serialized kernel launches for correct output on gfx1151. The fork's tags lag its optimization work by weeks, so both variants track the head of `master`.

The derivation is standalone rather than an override of nixpkgs' `llama-cpp`, because the consuming configuration substitutes its own nixpkgs and the `llama-cpp` recipe's internals differ between revisions. The CPU backend is built for every x86-64 level and selected at runtime, and all backends are loadable modules beside the executables in `bin/`, which is the layout Unsloth Studio expects when pointed at a custom llama.cpp directory.

To update to the latest commit:

```
nix run .#update-strix-llama-cpp
```

This queries the GitHub branches API for the current HEAD SHA and date, counts the commits to derive llama.cpp's build number, prefetches the source tarball hash, fetches the web UI's npm dependencies to obtain their hash, and rewrites `pkgs/strix-llama-cpp/default.nix`.

**wyoming-openai** packages [wyoming_openai](https://github.com/roryeckel/wyoming_openai), which lets Home Assistant's voice pipeline use any speech server that speaks OpenAI's audio API, by translating between the Wyoming protocol and that API. Upstream publishes pure-Python wheels, which are used directly. Its sentence splitter, `yasbd-lib`, and that library's two dependencies not in nixpkgs, `retrie` and `radicli`, are defined in the same derivation, since nothing else needs them. Upstream pins exact dependency versions, which are relaxed so the newer `openai` in nixpkgs is accepted. The package defines no console script, so `wyoming-openai` is a small launcher that runs the module.

To update to the latest release:

```
nix run .#update-wyoming-openai
```

This queries PyPI for the newest release and rewrites the version and wheel hash in `pkgs/wyoming-openai/default.nix`. Build the package afterwards to check that the pinned helper libraries still satisfy the new release.

**textgen** tracks release tags from the [oobabooga/textgen](https://github.com/oobabooga/textgen) GitHub
repository.  To update to the latest release:

```
nix run .#update-textgen
```

This queries the GitHub releases API, finds the newest `v<X.Y>` tag, prefetches
fresh hashes for all four variant assets (linux-cpu, linux-vulkan, linux-rocm, and
macos-arm64), and rewrites `pkgs/textgen/default.nix`.

**msty-studio** tracks versions published on the [Msty changelog](https://msty.ai/changelog).
To update to the latest release:

```
nix run .#update-msty-studio
```

This fetches the changelog, determines the latest version, prefetches new hashes for
both the Linux AppImage and macOS DMG, and rewrites `pkgs/msty-studio/default.nix`.

**vibe** tracks date+SHA release tags from the [Vibe GitHub repository](https://github.com/lynaghk/vibe).
To update to the latest release:

```
nix run .#update-vibe
```

This queries the GitHub releases API, finds the newest date+SHA tag, prefetches the
macOS ARM64 zip hash, and rewrites `pkgs/vibe/default.nix`.

**orion-browser** is pulled from Kagi's Flatpak repository at
`https://flatpak.orionbrowser.com/repo/beta/`, which is a plain OSTree repository. Kagi stopped publishing per-version `.flatpak` bundles after 0.3.0, so there is no versioned URL to fetch and no release feed to poll; the derivation instead pins the OSTree commit that the moving `beta` ref pointed at when the version was cut. To update to the latest beta build:

```
nix run .#update-orion-browser
```

This resolves the commit the `beta` ref currently points at and exits early if it matches the pinned one. Otherwise it reads the new version out of the application's AppStream metainfo, pulls the content, hashes the checkout, and rewrites `version`, `ostreeCommit`, and `outputHash` in `pkgs/orion-browser/default.nix`.

Two OSTree details keep the common case cheap: commit metadata can be fetched without any content, and `--subpath` retrieves just the metainfo file carrying the version number. Both cost a couple of kilobytes, so the ~75 MiB content pull only happens when the commit has actually moved. Note that the version number appears only in the application's own `com.kagi.Orion.metainfo.xml` — the repository's `appstream2` ref carries release entries with no version attributes, and the OSTree commit message does not record it either.

**whispering** tracks Whispering releases from the
[EpicenterHQ/epicenter](https://github.com/EpicenterHQ/epicenter) monorepo.  The
monorepo also publishes non-Whispering tags (e.g. `models/<name>` and `_assets`),
so the updater filters releases to those that match `v<X.Y.Z>` *and* ship a
Whispering AppImage asset.  To update to the latest release:

```
nix run .#update-whispering
```

This queries the GitHub releases API, finds the newest qualifying release, prefetches
fresh hashes for both the Linux x86_64 AppImage and the macOS aarch64 `.app` tarball,
and rewrites `pkgs/whispering/default.nix`.

**unsloth-desktop** tracks Unsloth Desktop releases from the [unslothai/unsloth](https://github.com/unslothai/unsloth) GitHub repository. Most releases in that repository are model announcements (e.g. "Qwen3.8-27B") rather than app versions, so the updater filters releases to those whose tag matches `v<X.Y.Z>-beta` *and* ship an `Unsloth-Desktop-*` asset. To update to the latest release:

```
nix run .#update-unsloth-desktop
```

This queries the GitHub releases API, finds the newest qualifying release, prefetches fresh hashes for both the Linux x86_64 AppImage and the macOS DMG, and rewrites `pkgs/unsloth-desktop/default.nix`.

**truenas-mcp** tracks GitHub release tags from the [truenas/truenas-mcp repository](https://github.com/truenas/truenas-mcp).
To update to the latest release:

```
nix run .#update-truenas-mcp
```

This uses `nix-update` under the hood. It queries the GitHub releases API, finds the newest
`v*` tag, and rewrites the `version`, `src.hash`, and `vendorHash` fields in
`pkgs/truenas-mcp/default.nix` automatically.

### Add a new package

1. Create a directory under `pkgs/`:

   ```
   pkgs/<package-name>/default.nix
   ```

2. Write the derivation in `default.nix`.

3. Expose it in `flake.nix`:

   ```nix
   packages.${system}.<package-name> = pkgs.callPackage ./pkgs/<package-name> { };
   ```

4. Stage the new files (`git add`) before building — Nix flakes only see tracked files.

5. Build with `nix build .#<package-name>` to confirm it works.

## Repo structure

```
.
├── flake.nix            # Flake definition; exposes packages and update apps
├── flake.lock           # Pinned input versions
├── pkgs/
│   └── <package-name>/
│       └── default.nix  # One derivation per directory
└── README.md
```

## Upstreaming to nixpkgs

When a package is stable and broadly useful, it belongs in nixpkgs rather than here.
See the checklist in `CLAUDE.md` before opening a PR.
