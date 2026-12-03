# Markdown / Formula Rendering Research

Research date: 2026-11-17. Scope: the current NotchTodo detail loading path, first-party documentation and dependency manifests of public projects, and small local measurements of the existing WebKit implementation. The production renderer and storage format were not replaced this time.

## Conclusion

Prioritize evaluating native MarkdownView + SwiftMath; reusing across details and prewarming the existing WebView are low-change performance comparisons. SQLite does not solve the main wait when opening a detail today.

The current TodoStore loads all entries from the local tasks.json into memory at initialization. Clicking an entry only hands the existing TodoItem to the detail view; the disk is not read again. The HTML, JS and fonts used for rendering are all bundled locally with the app. Reopening the sheet still creates a WKWebView, loads the page, then calls Markdown / KaTeX rendering and waits for fonts. The previous fix kept the WebView across edit/preview switches within the same detail session, but did not reuse it across sheets.

## Local measurements

Using a temporary copy of the current PreviewCoordinator with only timing instrumentation added, compiled as a standalone `-O` macOS test program, Swift 6.2.4 / arm64. Short handwritten notes were used; no user data was accessed. Each group creates a new WebView 3 times, then appends one text update each to measure reuse. The WebView is placed in a non-displayed NSWindow; the detail sheet was not run. Completion is defined as alphaValue returning to 1 after the JS/font completion callback, polled every 5 ms. These values are not on-screen first-frame time, nor full app click latency. The first sample includes the test process's first WebKit startup cost; later samples may be affected by process/system caches.

| Content | Runs | New → didFinish (ms) | Following JS + layout + font wait (ms) | Total new (ms) | Total reuse update (ms) |
|---|---:|---:|---:|---:|---:|
| Short Markdown | 1 | 646.4 | 12.0 | 660.0 | 6.2 |
| Short Markdown | 2 | 188.9 | 13.2 | 207.0 | 6.2 |
| Short Markdown | 3 | 180.2 | 7.5 | 191.5 | 6.2 |
| Short Markdown + inline/block formulas | 1 | 184.5 | 82.1 | 269.5 | 6.2 |
| Short Markdown + inline/block formulas | 2 | 178.9 | 50.4 | 229.5 | 6.2 |
| Short Markdown + inline/block formulas | 3 | 171.4 | 49.6 | 225.3 | 6.2 |

Reuse JS/font callback time: about 1.1–1.3 ms for ordinary notes, about 3.1–3.6 ms with formulas; the ~6 ms total is affected by polling precision. The conclusion is limited to these short samples: creating/loading the page is significantly more expensive than a content update after reuse, and first-time formula layout and font loading add separate cost. Native candidates were not measured, so this does not claim how much faster a specific native library is.

Temporary test source, the logged coordinator and raw results are in `/tmp/notchtodo-render-research/` (temporary directories aren't guaranteed to persist).

## How others implement it

### MarkdownView: cross-platform native preview

The [official repository](https://github.com/LiYanan2004/MarkdownView) parses with swift-markdown, displays with native SwiftUI views, and handles inline and block formulas with SwiftMath; it provides continuous text selection, shared parse results, and background/incremental streaming parse entry points. The current [Package.swift](https://github.com/LiYanan2004/MarkdownView/blob/main/Package.swift) supports macOS 13 / iOS 16 and later, with a Swift 6.2 toolchain requirement; the project targets macOS 14 / iOS 17 and the machine has Swift 6.2.4, so the baseline is broadly compatible, but actual integration still needs build confirmation. Highlighting depends on Highlightr; "native body/math" doesn't mean every auxiliary feature is free of JavaScript.

A good first candidate. The formula switch is `.markdownMathRenderingEnabled()`; official examples exist for the current `$...$` syntax. Pin a version/commit before adopting, rather than tracking a moving main.

### SwiftMath: native math component

The [official repository](https://github.com/mgriebling/SwiftMath) implements math typesetting through CoreText / CoreGraphics and other Apple frameworks, provides native tag-style components, supports iOS and macOS, and needs no WebView. It handles math expressions, not whole Markdown documents. Verify command coverage for existing KaTeX content, matrix/align environments, mixed Chinese, inline baseline and long formula wrapping; don't assume the two engines are fully equivalent.

### Nodes: native editor

[SwiftMarkdownEngine](https://github.com/nodes-app/swift-markdown-engine) is the AppKit / TextKit 2 editor used by the Nodes notes app, bridged into SwiftUI; the optional MarkdownEngineLatex module connects to SwiftMath. It suits a later "format-as-you-type" editing experience. Its current target is macOS 14+, and it is not a direct unified replacement for our macOS/iOS preview on both platforms.

### QuickMD: long-document reader

[The official implementation notes](https://github.com/b451c/quickmd#under-the-hood): a native NSTextView inside a virtualized NSTableView displays content block by block; math uses a vendored SwiftMath, plus an image cache. Worth borrowing "lay out only the blocks that need displaying" and caching, rather than copying a whole document reader for short to-dos.

### Textual: native rich text and math attachments

The [official repository](https://github.com/gonzalezreal/textual) follows the SwiftUI Text rendering chain, converts markup into attributed text, parses attachments asynchronously, and displays math as inline/block attachments; it depends on [SwiftUIMath](https://github.com/gonzalezreal/swiftui-math), which draws math natively as vectors. The current Textual [Package.swift](https://github.com/gonzalezreal/textual/blob/main/Package.swift) requires macOS 15 / iOS 18, above this project's minimum, so it is a fallback rather than a reason to raise the system requirement.

### Microsoft SwiftStreamingMarkdown: streaming output

The [official repository](https://github.com/microsoft/SwiftStreamingMarkdown) provides native math and streaming Markdown; its [dependency manifest](https://github.com/microsoft/SwiftStreamingMarkdown/blob/main/Package.swift) uses swift-markdown and an iosMath fork. Its minimum system version covers the current project, but it targets the Markdown subset common in LLM output; the documented inline math syntax is `\(...\)`, and compatibility with this project's `$...$` needs unit-test confirmation. To-do details have no streaming output need, so it ranks below MarkdownView.

## What storage and caching each solve

SQLite can support per-entry reads and writes, queries over large data volumes, and [FTS5 full-text search](https://www.sqlite.org/fts5.html). Current saving rewrites the entire JSON, which does have room for improvement as data grows; but the data for a detail click is already in memory, and changing the database wouldn't save the WebKit and typesetting cost.

If the goal is "content is there the moment you click", cache parse/typeset results rather than only raw Markdown: the document parse cache expires by entry and content version; a formula cache must also account for formula text, font, size, display mode, and the color/scale/layout width the cached form needs. Limit cache capacity; don't keep a WebView alive permanently for every entry.

## Suggested next stage

1. Compare three implementations: the current WebView, reusing a prewarmed WebView when opening a new detail, and MarkdownView + SwiftMath.
2. Unified samples: empty note, ordinary Markdown, table/task list/code, mixed Chinese/English inline formulas, matrices and multi-line formulas, long notes, invalid syntax.
3. Measure on the same machine in Release configuration: first open, repeated opens, switching entries, returning from edit; distinguish parse completion from the truly visible first frame, and record memory and median/tail latency.
4. Replace the default renderer only after the native path passes compatibility and experience validation; decide the fallback strategy for complex unsupported formulas separately.
5. Decide on SQLite separately based on entry count, search and save cost; don't bundle it with this rendering change.
