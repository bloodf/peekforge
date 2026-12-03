---
title: PeekForge demo
tags: [markdown, quick-look]
---

# Print queue :rocket:

> [!TIP]
> Press **Space** in Finder on any `.md`, `.stl`, `.3mf` or `.step` file.

| Part | Material | Time | Status |
|---|---|---:|:---:|
| Vase | PLA ×4 colors | 3h 12m | ✅ |
| Bracket | PETG | 48m | ⏳ |

- [x] Slice the vase
- [ ] Swap the nozzle to 0.6 mm

```mermaid
flowchart LR
  A[Model] --> B{Slicer}
  B -->|G-code| C[Printer]
  B -->|3MF| D[PeekForge]
```

Volume of the vase wall: $V = \int_0^{h} \pi\,\big(r_o(z)^2 - r_i(z)^2\big)\,dz$

```swift
let scene = try ModelLoader.load(url)
```

Footnotes work too[^1].

[^1]: Rendered fully offline.
