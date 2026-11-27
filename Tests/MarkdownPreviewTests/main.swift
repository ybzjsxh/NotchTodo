import AppKit
import WebKit

@main
struct MarkdownPreviewTests {
    @MainActor
    static func main() async throws {
        _ = NSApplication.shared
        var failure: PreviewFailure?
        let coordinator = PreviewCoordinator(onError: { failure = $0 })
        let view = coordinator.makeView(source: "# First\n\n$E=mc^2$", dark: false, accent: "#73B7FF")
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = view
        precondition(view.alphaValue == 0, "Cold renderer must not be visible")

        func waitForRender() async throws {
            for _ in 0..<500 {
                if let failure { fatalError(failure.rawValue) }
                if view.alphaValue == 1 { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            fatalError("Preview timed out")
        }
        func check(_ script: String, _ message: String) async throws {
            let result = try await view.evaluateJavaScript(script)
            precondition(result as? Bool == true, message)
        }
        try await waitForRender()
        try await check("document.documentElement.dataset.appearance === 'light' && getComputedStyle(document.body).backgroundColor === 'rgba(0, 0, 0, 0)'", "Light theme and transparent background")
        try await check("document.querySelector('h1').textContent === 'First' && document.querySelector('.katex') !== null && document.fonts.status === 'loaded'", "Markdown and formula fonts ready before reveal")
        _ = try await view.evaluateJavaScript("window.retainedDocument = true")

        coordinator.update("# Draft", isActive: false, dark: false, accent: "#73B7FF")
        precondition(view.alphaValue == 0, "Stale content must be concealed")
        try await check("document.querySelector('h1').textContent === 'First'", "Editing must defer rendering")
        coordinator.update("# Draft", isActive: true, dark: false, accent: "#73B7FF")
        try await waitForRender()
        try await check("window.retainedDocument && document.querySelector('h1').textContent === 'Draft'", "Return to preview reuses the document")

        coordinator.update("# Stale", isActive: true, dark: true, accent: "#BAE87D")
        coordinator.update("# Latest\n\n<script>window.unsafe = true</script>", isActive: true, dark: false, accent: "#73B7FF")
        try await waitForRender()
        try await check("document.querySelector('h1').textContent === 'Latest' && document.documentElement.dataset.appearance === 'light' && !window.unsafe && !document.querySelector('#content script')", "Latest render wins and HTML remains sanitized")
        _ = try await view.evaluateJavaScript("window.savedRender = window.renderNote; window.renderNote = () => { throw new Error('test failure'); }; true")
        coordinator.update("# Failure", isActive: true, dark: false, accent: "#73B7FF")
        for _ in 0..<500 {
            if failure != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        precondition(failure == .loadFailed && view.alphaValue == 0, "Render failure must report an error without revealing stale content")
        _ = try await view.evaluateJavaScript("window.renderNote = window.savedRender; true")
        failure = nil
        coordinator.update("# Recovered", isActive: true, dark: false, accent: "#73B7FF")
        try await waitForRender()
        try await check("document.querySelector('h1').textContent === 'Recovered'", "Renderer recovers on subsequent content update")

        var changes: [(Int, Bool)] = []
        coordinator.onChecklistChange = { changes.append(($0, $1)) }
        let checklistNote = """
        - [☐](#test-task-0) 重画图 2 $E=mc^2$
          - [☐](#test-task-1) 核对引用
        - [☐](#test-task-2) 核对引用

        > 2. [☐](#test-task-3) 校对公式

        $$
        E=mc^2
        $$

        | 内容 | 状态 |
        | --- | --- |
        | 图 2 | 待修改 |

        ```markdown
        - [ ] 示例
        ```

        <input type="checkbox" class="authored-checkbox">
        """
        let checklist = PreviewChecklist(anchorPrefix: "test-task-", states: [false, true, false, true], fallbackLabel: "Subtask")
        coordinator.update(checklistNote, isActive: true, dark: false, accent: "#73B7FF", checklist: checklist)
        try await waitForRender()
        try await check("""
        window.controls = [...document.querySelectorAll('.checklist-control')];
        controls.length === 4 && !controls[0].checked && controls[1].checked && !controls[2].checked
          && controls[3].checked && controls[3].closest('blockquote') !== null
          && controls[1].getAttribute('aria-label') === '核对引用'
          && document.querySelectorAll('.katex').length === 2 && document.querySelector('.katex-display')
          && document.querySelector('table')
          && document.querySelector('pre').textContent.includes('- [ ] 示例')
        """, "Interactive subtasks coexist with formulas, tables, and code")
        _ = try await view.evaluateJavaScript("document.querySelector('.authored-checkbox').click(); controls[1].click(); controls[2].click(); true")
        for _ in 0..<500 {
            if changes.count >= 2 { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        precondition(changes.count == 2 && changes[0] == (1, false) && changes[1] == (2, true), "Each click sends the state of its exact source entry")
        let synced = PreviewChecklist(anchorPrefix: "test-task-", states: [true, false, true, true], fallbackLabel: "Subtask")
        coordinator.update(checklistNote, isActive: true, dark: false, accent: "#73B7FF", checklist: synced)
        try await check("controls[0] === document.querySelector('.checklist-control') && controls[0].checked && !controls[1].checked && controls[2].checked", "State-only changes retain existing controls")

        let styledNote = "# Typography\n\n" + checklistNote
        coordinator.update(styledNote, isActive: true, dark: false, accent: "#73B7FF", checklist: synced)
        try await waitForRender()
        var typography = NoteTypography()
        typography.body = .georgia
        typography.heading = .avenirNext
        typography.code = .courierNew
        typography.pointSize = 20
        coordinator.update(styledNote, isActive: true, dark: false, accent: "#73B7FF",
                           checklist: synced, typography: typography, scale: 1.2)
        try await waitForRender()
        try await check("""
        getComputedStyle(document.body).fontSize === '24px'
          && getComputedStyle(document.body).fontFamily.includes('Georgia')
          && getComputedStyle(document.querySelector('h1')).fontFamily.includes('Avenir Next')
          && getComputedStyle(document.querySelector('pre code')).fontFamily.includes('Courier New')
          && parseFloat(getComputedStyle(document.querySelector('table')).fontSize) > 13
          && document.querySelectorAll('.katex').length === 2
          && document.querySelector('.checklist-control').checked
        """, "Typography changes on the same note and preserves formulas, tables, and subtasks")

        let imageID = UUID()
        let otherID = UUID()
        let bitmap = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let png = NSBitmapImageRep(cgImage: bitmap.makeImage()!).representation(using: .png, properties: [:])!
        coordinator.loadImage = { $0 == imageID ? png : nil }
        var openedImage: UUID?
        coordinator.onImageOpen = { openedImage = $0 }
        let imageNote = """
        上文

        ![Local](\(NoteImageURL.string(for: imageID)))

        下文

        ![Unavailable](\(NoteImageURL.string(for: otherID)))

        [Link](\(NoteImageURL.string(for: imageID)))
        """
        coordinator.update(imageNote, isActive: true, dark: false, accent: "#73B7FF")
        try await waitForRender()
        let loadedImages = try await view.callAsyncJavaScript("""
        const images = [...document.querySelectorAll('#content img')];
        await Promise.allSettled(images.map(img => { img.loading = 'eager'; return img.decode(); }));
        return images.length === 2 && images[0].naturalWidth === 4 && images[1].naturalWidth === 0
            && images[0].closest('p').previousElementSibling.textContent === '上文'
            && images[0].closest('p').nextElementSibling.textContent === '下文'
            && !document.querySelector('#content a').hasAttribute('href');
        """, arguments: [:], in: nil, contentWorld: .page)
        precondition(loadedImages as? Bool == true, "Only the current note's images load at their Markdown positions")
        _ = try await view.evaluateJavaScript("document.querySelector('.note-image').click(); true")
        for _ in 0..<500 {
            if openedImage != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        precondition(openedImage == imageID, "Clicking an embedded image opens the same image")
        print("PASS: deferred Markdown, sanitization, formulas, tables, checklists, typography, and embedded local images")
    }
}
