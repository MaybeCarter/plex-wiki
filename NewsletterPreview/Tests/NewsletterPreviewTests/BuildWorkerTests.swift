import Foundation
import Testing
@testable import NewsletterPreview

/// Runs real python3 against small scripts that misbehave in particular ways.
struct BuildWorkerTests {
    private func script(_ source: String) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "BuildWorkerTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "build_newsletter.py")
        try source.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    @Test func printingDoesNotBreakTheProtocol() async throws {
        let worker = try BuildWorker(scriptURL: script("""
            import sys
            def build(src):
                print("debugging", src)
                print("x" * 200000, file=sys.stderr)
                return "<p>ok</p>"
            """))
        #expect(try await worker.build("one").html == "<p>ok</p>")
        #expect(try await worker.build("two").html == "<p>ok</p>")
        await worker.stop()
    }

    @Test func stuckScriptIsStopped() async throws {
        let worker = try BuildWorker(scriptURL: script("def build(src):\n    while True: pass\n"), timeout: .seconds(1))
        let start = ContinuousClock.now
        await #expect {
            _ = try await worker.build("hi")
        } throws: { error in
            guard case .exited(let message) = error as? BuildWorker.WorkerError else { return false }
            return message.contains("infinite loop")
        }
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func syntaxErrorReportsTraceback() async throws {
        let worker = try BuildWorker(scriptURL: script("def build(src)\n    return 1\n"))
        await #expect {
            _ = try await worker.build("hi")
        } throws: { error in
            (error as? BuildWorker.WorkerError)?.message.contains("SyntaxError") == true
        }
        await worker.stop()
    }

    @Test func folderReachesScriptsThatTakeIt() async throws {
        let worker = try BuildWorker(scriptURL: script("""
            def build_preview(src, folder=None):
                return folder or "none", []
            """))
        #expect(try await worker.build("hi", folder: URL(filePath: "/tmp/june")).html == "/tmp/june")
        #expect(try await worker.build("hi").html == "none")
        await worker.stop()
    }

    @Test func olderScriptStillBuilds() async throws {
        let worker = try BuildWorker(scriptURL: script("def build(src):\n    return '<p>' + src + '</p>'\n"))
        #expect(try await worker.describe() == nil)
        let output = try await worker.build("hi")
        #expect(output.html == "<p>hi</p>")
        #expect(output.warnings.isEmpty)
        #expect(output.placeholders.isEmpty)
        await worker.stop()
    }

    /// The newsletter script in this repository, which the app is built around.
    @Test func realScript() async throws {
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "newletters/build_newsletter.py")
        try #require(FileManager.default.fileExists(atPath: url.path))
        let worker = try BuildWorker(scriptURL: url)

        let syntax = try #require(try await worker.describe())
        #expect(syntax.themes.map(\.name) == ["default", "outage", "resolved"])
        #expect(syntax.themeName(forFrontMatter: "red") == "outage")
        #expect(syntax.subject(forFrontMatterTheme: "fixed", date: "Dec 2026") == "Hyperdrive Restored")
        #expect(syntax.subject(forFrontMatterTheme: nil, date: "Dec 2026") == "Hyperdrive Newsletter: Dec 2026")
        #expect(syntax.blocks.contains { $0.name == "note" && $0.wrapsSelection })
        #expect(syntax.blocks.contains { $0.name == "status" })
        #expect(syntax.blocks.contains { $0.name == "awards" && $0.symbol == "medal" })
        #expect(syntax.blocks.contains { $0.name == "footer" && $0.example.contains("Open Plex | https://app.plex.tv") })
        #expect(syntax.templates?.map(\.theme) == ["default", "outage", "resolved"])
        #expect(syntax.blocks.contains { $0.name == "ps" })

        // Indented items go in a list inside the item above; [ps] goes after the sign-off.
        let extras = try await worker.build("Hi\n\n1. One\n   * Inside\n1. Two\n\n[ps]\nP.S. Later\n[/ps]\n\nLast\n")
        let html = extras.html
        #expect(extras.warnings.isEmpty)
        #expect(html.contains("One\n") && html.range(of: #"One\s*<ul[^>]*>\s*<li[^>]*>Inside</li>"#, options: .regularExpression) != nil)
        let signoff = try #require(html.range(of: ">Carter</p>"))
        let ps = try #require(html.range(of: "P.S. Later"))
        let last = try #require(html.range(of: "Last"))
        #expect(last.lowerBound < signoff.lowerBound && signoff.lowerBound < ps.lowerBound)

        // Code is shown as typed, and the formatting around it still works.
        let code = try await worker.build("The `/a_b_c` API, `<b>**x**</b>`, **`y`** and `A &#124; B`. A lone ` stays.").html
        #expect(code.range(of: #"The <code [^>]*>/a_b_c</code> API"#, options: .regularExpression) != nil)
        #expect(code.contains(">&lt;b&gt;**x**&lt;/b&gt;</code>"))
        #expect(code.range(of: #"<strong [^>]*><code [^>]*>y</code></strong>"#, options: .regularExpression) != nil)
        #expect(code.contains(">A &#124; B</code>. A lone ` stays."))

        // Placeholders show in color without their braces, and are reported, unless they're code.
        let draft = try await worker.build("Up {{52}}%, `{{x}}`, {{12} left.\n\n[img] a.png | | Shows {{9,250}} hours\n")
        #expect(draft.placeholders == ["{{52}}", "{{", "{{9,250}}"])
        #expect(draft.html.range(of: #"Up <span style="color:[^"]*">52</span>%, <code [^>]*>\{\{x\}\}</code>"#, options: .regularExpression) != nil)
        #expect(draft.html.contains(#"alt="Shows 9,250 hours""#))
        #expect(extras.placeholders.isEmpty)

        let output = try await worker.build("---\ndate: Jun 2026\n---\n\nHi all!\n\n[note]\nUnclosed\n")
        #expect(output.html.contains(#"data-line="5""#))
        #expect(output.html.contains("prefers-color-scheme: dark"))
        #expect(output.warnings == [BuildWarning(line: 7, message: "[note] is never closed, so everything after it is inside the block. Add [/note] where the block should end.")])

        // A newsletter in its own folder reaches the header image in the script's folder.
        let issue = url.deletingLastPathComponent().appending(path: "20260617")
        #expect(try await worker.build("Hi", folder: issue).html.contains(#"src="../headers/hyperdrive-header.png""#))
        await worker.stop()
    }
}
