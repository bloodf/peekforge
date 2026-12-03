<p align="center"><img src="docs/images/banner.png" alt="PeekForge: Quick Look for Markdown and 3D printing files"></p>

# PeekForge

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE) ![macOS 15+](https://img.shields.io/badge/macOS-15%2B-blue)

Quick Look (Space-bar preview) for Markdown and 3D-printing / CAD files on macOS.

<p align="center">
  <img src="docs/images/shot-3mf-dark.png" width="49%" alt="Multi-color 3MF preview">
  <img src="docs/images/shot-md-dark.png" width="40%" alt="Markdown preview with Mermaid, KaTeX and alerts">
</p>

<p align="center"><sub>Real renders from PeekForge of <a href="docs/demo/multicolor-vase.3mf">docs/demo/multicolor-vase.3mf</a> (Bambu-style painted 3MF, 4 filaments) and <a href="docs/demo/demo.md">docs/demo/demo.md</a>.</sub></p>

| Format | Preview | Thumbnail | Notes |
|---|---|---|---|
| Markdown (`.md`, `.markdown`) | ✓ | system | GFM tables, task lists, footnotes, Mermaid, KaTeX (`$…$`, `$$…$$`, ```` ```math ````), Graphviz (```` ```dot ````), GitHub alerts (`> [!NOTE]`), `::: note/tip/warning/details` containers, emoji, front matter, `[[toc]]`, syntax highlighting |
| STL (binary + ASCII) | ✓ | ✓ | |
| 3MF | ✓ | ✓ | Core materials and color groups, plus Bambu Studio / OrcaSlicer / PrusaSlicer multi-material: painted triangles, per-object/part extruders, filament colors from the project |
| STEP / STP, IGES / IGS | ✓ | ✓ | OpenCascade 7.9, keeps part and face colors |
| GLB / glTF | ✓ | ✓ | GLTFKit2 |
| OBJ, PLY, USD/USDZ, ABC | ✓ | ✓ | ModelIO |

3D previews are interactive: drag to orbit, scroll or pinch to zoom, two-finger drag or right-drag to pan. The bottom bar shows the model size in file units (mm for printing formats) and the triangle count. Z-up formats (STL, 3MF, STEP, IGES) are turned upright automatically.

## Install

```sh
brew install --cask bloodf/tap/peekforge
```

Or download `PeekForge-<version>.zip` from [Releases](https://github.com/bloodf/peekforge/releases), unzip, and move `PeekForge.app` to `/Applications`. Releases are signed with a Developer ID, notarized, and universal (Apple silicon + Intel). macOS 15 or later.

Launch PeekForge once so macOS registers the extensions. If previews don't appear, enable PeekForge in **System Settings › General › Login Items & Extensions › Quick Look**, then run `qlmanage -r && qlmanage -r cache`.

## Build from source

Requirements: Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen), CMake and Ninja.

```sh
brew install xcodegen cmake ninja
Scripts/build-occt.sh          # one-time: static universal OpenCascade into vendor/occt
xcodegen generate
xcodebuild -project PeekForge.xcodeproj -scheme PeekForge -configuration Release -derivedDataPath build build
```

Set `DEVELOPMENT_TEAM` in `project.yml` to your own team ID.

The Markdown renderer lives in `web/` and is prebuilt into `Resources/Web`, which is committed, so an Xcode build does not need a JS toolchain. To rebuild it after changing `web/`:

```sh
cd web && ./build.sh   # needs bun
```

`Scripts/release.sh` archives, signs with Developer ID, notarizes (notarytool keychain profile `peekforge`), staples and zips a release.

## Tests

```sh
xcodebuild -project PeekForge.xcodeproj -scheme PeekForge -derivedDataPath build test
```

The tests cover 3MF parsing (materials, components, Bambu paint and filament colors, Prusa color config), paint bitstream decoding, STL/GLB loading, and an end-to-end WKWebView render that checks Mermaid, Graphviz, KaTeX, tables, alerts, footnotes and highlighting.

## Known limits

- **3MF paint:** a painted triangle takes its dominant paint color. Sub-triangle paint borders are not rebuilt, so very coarse meshes with fine painting look blocky.
- **Markdown relative images** (`![](img.png)`) don't load: the sandboxed extension can only read the file being previewed. Remote `https:` images do load. Scripts in Markdown never run (CSP).
- **Split `.gltf` / OBJ+MTL:** in Quick Look, separate `.bin`, `.mtl` and texture files next to the model can't be read (sandbox). The host app has the same sandbox limit. Self-contained `.glb` works fully.
- **Other Quick Look extensions win sometimes:** if another app also handles a type (for example ThumbHost3mf for 3MF thumbnails, QuickLookStep for STEP, or the system SceneKit previewer for STL/OBJ), macOS may pick that one. Turn the other one off in **System Settings › General › Login Items & Extensions › Quick Look**.
- **STEP mesh quality** is fixed at 0.15% of the model's diagonal. Very large assemblies can take a few seconds.

## Try it

`docs/demo/` holds a painted 4-color 3MF and a Markdown file that uses most of the supported extensions. Select either one in Finder and press Space.

## License

MIT, see [LICENSE](LICENSE).

Bundled third-party components keep their own licenses: OpenCascade is LGPL-2.1 with an exception and is linked dynamically. Mermaid, KaTeX, highlight.js, markdown-it and its plugins are MIT/BSD. Viz.js (Graphviz) is MIT, and Graphviz itself is EPL.
