import XCTest
@testable import PeekForgeKit

@MainActor
final class MarkdownTests: XCTestCase {
    func testRendersExtensions() async throws {
        let markdown = """
        ---
        title: Demo
        ---
        # Title
        | a | b |
        |---|---|
        | 1 | 2 |

        - [x] done :rocket:

        Inline $E=mc^2$ and footnote[^1].

        > [!WARNING]
        > Careful

        ```mermaid
        graph TD; A-->B
        ```

        ```dot
        digraph { a -> b }
        ```

        ```swift
        let x = 1
        ```

        [^1]: Note.
        """
        let view = MarkdownPreviewView()
        try await view.render(markdown)
        let checks: [String: String] = [
            "table": "document.querySelectorAll('table').length",
            "task": "document.querySelectorAll('.task-list-item input[checked]').length",
            "katex": "document.querySelectorAll('.katex').length",
            "footnote": "document.querySelectorAll('.footnotes li').length",
            "alert": "document.querySelectorAll('.markdown-alert-warning').length",
            "mermaid": "document.querySelectorAll('.mermaid svg').length",
            "graphviz": "document.querySelectorAll('.graphviz svg').length",
            "highlight": "document.querySelectorAll('.hljs-keyword').length",
            "frontmatter": "document.querySelectorAll('.front-matter').length",
        ]
        for (name, script) in checks {
            let count = try await view.evaluate(script) as? Int ?? 0
            XCTAssertGreaterThan(count, 0, "\(name) did not render")
        }
        let emoji = try await view.evaluate("document.body.innerText.includes('🚀')") as? Bool
        XCTAssertEqual(emoji, true)
    }
}
