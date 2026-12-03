import SwiftUI
import UniformTypeIdentifiers
import PeekForgeKit

@main
struct PeekForgeApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 640, minHeight: 480)
        }
    }
}

struct ContentView: View {
    @State private var file: URL?
    @State private var importing = false

    var body: some View {
        Group {
            if let file {
                PreviewHost(url: file).id(file)
            } else {
                Instructions()
            }
        }
        .toolbar {
            Button("Open…", systemImage: "folder") { importing = true }
        }
        .navigationTitle(file?.lastPathComponent ?? "PeekForge")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            if case .success(let url) = result { open(url) }
        }
        .onOpenURL(perform: open)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            open(url)
            return true
        }
    }

    private func open(_ url: URL) {
        file?.stopAccessingSecurityScopedResource()
        _ = url.startAccessingSecurityScopedResource()
        file = url
    }
}

private struct Instructions: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("PeekForge").font(.largeTitle.bold())
            Text("Select a file in Finder and press Space.")
            Text("Markdown: GFM, Mermaid, KaTeX math, Graphviz, footnotes, task lists, alerts, emoji, TOC.")
            Text("3D: STL, 3MF (slicer multi-color), STEP/STP, IGES, OBJ, PLY, GLB/glTF, USD/USDZ.")
            Text("Previews not showing? Keep this app in /Applications, launch it once, then check System Settings › General › Login Items & Extensions › Quick Look.")
                .foregroundStyle(.secondary)
            Text("Drop a file here or use Open… to preview it in this window.")
                .foregroundStyle(.secondary)
        }
        .padding(32)
        .frame(maxWidth: 560)
    }
}

private struct PreviewHost: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        Task { @MainActor in
            let content: NSView
            do {
                content = try await PreviewFactory.makeView(for: url)
            } catch {
                content = NSTextField(wrappingLabelWithString: "Could not preview \(url.lastPathComponent): \(error.localizedDescription)")
            }
            content.frame = container.bounds
            content.autoresizingMask = [.width, .height]
            container.addSubview(content)
        }
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
