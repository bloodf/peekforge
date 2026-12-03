# PeekForge

Quick Look (Space-bar preview) for Markdown and 3D-printing / CAD files on macOS.

| Format | Preview | Thumbnail | Notes |
|---|---|---|---|
| Markdown (`.md`, `.markdown`) | ✓ | system | GFM tables, task lists, footnotes, Mermaid, KaTeX (`$…$`, `$$…$$`, ```` ```math ````), Graphviz (```` ```dot ````), GitHub alerts (`> [!NOTE]`), `::: note/tip/warning/details` containers, emoji, front matter, `[[toc]]`, syntax highlighting |
| STL (binary + ASCII) | ✓ | ✓ | |
| 3MF | ✓ | ✓ | Core materials and color groups, plus Bambu Studio / OrcaSlicer / PrusaSlicer multi-material: painted triangles, per-object/part extruders, filament colors from the project |
| STEP / STP, IGES / IGS | ✓ | ✓ | OpenCascade 7.9, keeps part and face colors |
| GLB / glTF | ✓ | ✓ | GLTFKit2 |
| OBJ, PLY, USD/USDZ, ABC | ✓ | ✓ | ModelIO |

3D previews are interactive: drag to orbit, scroll or pinch to zoom, two-finger drag or right-drag to pan. The bottom bar shows the model size in file units (mm for printing formats) and the triangle count. Z-up formats (STL, 3MF, STEP, IGES) are turned upright automatically.

## Build

Requirements: Xcode 26+, [XcodeGen](https://github.com/yonaskolb/XcodeGen), Homebrew `opencascade`.

```sh
brew install xcodegen opencascade
xcodegen generate
xcodebuild -project PeekForge.xcodeproj -scheme PeekForge -configuration Release -derivedDataPath build build
```

Set `DEVELOPMENT_TEAM` in `project.yml` to your own team ID.

`Scripts/embed-occt.sh` runs as the app's last build phase. It copies the OpenCascade dylibs and their dependencies (tbb, freetype, …) into `PeekForge.app/Contents/Frameworks`, rewrites their install names to `@rpath`, and re-signs them. The app is about 70 MB, mostly OpenCascade.

The Markdown renderer lives in `web/` and is prebuilt into `Resources/Web`, which is committed, so an Xcode build does not need a JS toolchain. To rebuild it after changing `web/`:

```sh
cd web && ./build.sh   # needs bun
```

## Install

1. Copy `build/Build/Products/Release/PeekForge.app` to `/Applications`.
2. Launch it once. This registers the extensions.
3. If previews still don't appear, enable PeekForge in **System Settings › General › Login Items & Extensions › Quick Look**, then run `qlmanage -r && qlmanage -r cache`.

## Tests

```sh
xcodebuild -project PeekForge.xcodeproj -scheme PeekForge -derivedDataPath build test
```

The tests cover 3MF parsing (materials, components, Bambu paint and filament colors, Prusa color config), paint bitstream decoding, STL/GLB loading, and an end-to-end WKWebView render that checks Mermaid, Graphviz, KaTeX, tables, alerts, footnotes and highlighting.

## Known limits

- **3MF paint:** a painted triangle takes its dominant paint color. Sub-triangle paint borders are not rebuilt, so very coarse meshes with fine painting look blocky.
- **Markdown relative images** (`![](img.png)`) don't load: the sandboxed extension can only read the file being previewed. Remote `https:` images do load. Scripts in Markdown never run (CSP).
- **Split `.gltf` / OBJ+MTL:** in Quick Look, separate `.bin`, `.mtl` and texture files next to the model can't be read (sandbox). Self-contained `.glb` works fully, and the host app opens split files fine.
- **System-owned types:** if another installed app (for example a slicer or Reality Composer) also registers a Quick Look generator for `.glb` or `.obj`, macOS may choose that one instead.
- **STEP mesh quality** is fixed at 0.15% of the model's diagonal. Very large assemblies can take a few seconds.

## License notes

OpenCascade is LGPL-2.1 with an exception, and it is linked dynamically. Mermaid, KaTeX, highlight.js, markdown-it and its plugins are MIT/BSD. Viz.js (Graphviz) is MIT, and Graphviz itself is EPL.
