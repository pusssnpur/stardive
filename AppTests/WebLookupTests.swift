import XCTest
@testable import Stardive

final class WebLookupTests: XCTestCase {
    func testSearchResultsArePulledFromTheResultsPage() throws {
        let html = #"""
        <html><body>
        <div class="result">
          <h2 class="result__title">
            <a rel="nofollow" class="result__a" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Fweather%3Fq%3Dlisbon&amp;rut=abc">Weather in <b>Lisbon</b> &amp; more</a>
          </h2>
          <a class="result__snippet" href="//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Fweather%3Fq%3Dlisbon">Sunny and 21&deg;C with a light breeze.</a>
        </div>
        <div class="result">
          <h2 class="result__title">
            <a rel="nofollow" class="result__a" href="https://docs.example.org/guide">A &lt;real&gt; link</a>
          </h2>
          <div class="result__snippet">Read the <b>guide</b> first.</div>
        </div>
        <div class="result">
          <a class="result__a" href="//duckduckgo.com/y.js?ad_domain=shop.example">An ad</a>
        </div>
        </body></html>
        """#
        let results = WebText.searchResults(fromHTML: html)
        XCTAssertEqual(results.count, 2)
        XCTAssertEqual(results[0].title, "Weather in Lisbon & more")
        XCTAssertEqual(results[0].url.absoluteString, "https://example.com/weather?q=lisbon")
        XCTAssertEqual(results[0].snippet, "Sunny and 21°C with a light breeze.")
        XCTAssertEqual(results[1].title, "A <real> link")
        XCTAssertEqual(results[1].url.absoluteString, "https://docs.example.org/guide")
        XCTAssertEqual(results[1].snippet, "Read the guide first.")
    }

    func testSearchResultsStopAtTheLimit() {
        let html = (1...8).map { index in
            #"<a class="result__a" href="https://example.com/\#(index)">Result \#(index)</a>"#
        }.joined()
        XCTAssertEqual(WebText.searchResults(fromHTML: html, limit: 3).count, 3)
    }

    func testResultLinksSkipScriptsAndDecodeRedirects() throws {
        let redirect = WebText.resultLink(
            from: "//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Fa%3Fb%3D1%26c%3D2&amp;rut=x"
        )
        XCTAssertEqual(redirect?.absoluteString, "https://example.com/a?b=1&c=2")
        XCTAssertEqual(WebText.resultLink(from: "https://example.com")?.absoluteString, "https://example.com")
        XCTAssertNil(WebText.resultLink(from: "javascript:alert(1)"))
        XCTAssertNil(WebText.resultLink(from: "//duckduckgo.com/y.js?ad_domain=x"))
        XCTAssertNil(WebText.resultLink(from: ""))
        XCTAssertNil(WebText.resultLink(from: "duckduckgo.com/l/?uddg=not-a-link"))
    }

    func testReadableTextRemovesScriptsStylesAndControls() {
        let html = """
        <!DOCTYPE html>
        <html><head><title>Page title &amp; more</title><style>body { color: red; }</style></head>
        <body>
        <nav><a href="/home">Home</a></nav>
        <article>
        <h1>Hello &amp; welcome</h1>
        <p>First   paragraph with <b>bold</b> text.</p>
        <script>var x = "<p>not text</p>";</script>
        <p>Second paragraph &#8217;s line.<br>Next line&#x21;</p>
        </article>
        </body></html>
        """
        let text = WebText.readableText(fromHTML: html)
        XCTAssertEqual(text, "Home\nHello & welcome\nFirst paragraph with bold text.\nSecond paragraph ’s line.\nNext line!")
        XCTAssertEqual(WebText.title(fromHTML: html), "Page title & more")
        XCTAssertFalse(text.contains("color: red"))
        XCTAssertFalse(text.contains("not text"))
    }

    func testTitleFallsBackToTheHeading() {
        let html = "<html><body><div><h1>The heading</h1><p>Body</p></div></body></html>"
        XCTAssertEqual(WebText.title(fromHTML: html), "The heading")
        XCTAssertEqual(WebText.title(fromHTML: "<p>No title</p>"), "")
    }

    func testEntitiesDecode() {
        XCTAssertEqual(WebText.decode("a &amp; b &lt;c&gt; &quot;d&quot; &#39;e&#39; &#x41;&nbsp;!"), "a & b <c> \"d\" 'e' A !")
        XCTAssertEqual(WebText.decode("plain text without entities"), "plain text without entities")
        XCTAssertEqual(WebText.decode("unknown &notreal; stays"), "unknown &notreal; stays")
    }

    func testAddressLookupAndSafeURL() throws {
        XCTAssertEqual(WebLookup.address(from: "example.com/path")?.absoluteString, "https://example.com/path")
        XCTAssertEqual(WebLookup.address(from: "  https://example.com/a  ")?.absoluteString, "https://example.com/a")
        XCTAssertNil(WebLookup.address(from: "what is swift"))
        XCTAssertNil(WebLookup.address(from: "javascript:alert(1)"))
        XCTAssertNil(WebLookup.address(from: "lisbon"))
        XCTAssertNil(WebLookup.address(from: ""))
        XCTAssertEqual(try WebLookup.safeURL(URL(string: "https://example.com")!).absoluteString, "https://example.com")
        XCTAssertThrowsError(try WebLookup.safeURL(URL(string: "file:///etc/passwd")!))
        XCTAssertThrowsError(try WebLookup.safeURL(URL(string: "stardive://chat")!))
    }

    func testContextNamesTheSourcesAndKeepsTheQuestion() {
        let result = WebSearchResult(
            title: "Weather in Lisbon", url: URL(string: "https://example.com/weather")!,
            snippet: "Sunny and 21°C"
        )
        let page = WebPage(
            url: URL(string: "https://example.com/weather")!,
            title: "Weather in Lisbon",
            text: String(repeating: "Sunny. ", count: 400)
        )
        let answer = WebAnswer(query: "weather in lisbon", results: [result], pages: [page])
        let context = WebLookup.context(for: answer)
        XCTAssertTrue(context.contains("weather in lisbon"))
        XCTAssertTrue(context.contains("[1] Weather in Lisbon"))
        XCTAssertTrue(context.contains("https://example.com/weather"))
        XCTAssertTrue(context.contains("Page 1: Weather in Lisbon"))
        XCTAssertLessThan(context.count, 4000)
        XCTAssertEqual(answer.sources.count, 1)
        XCTAssertEqual(answer.sources.first?.url.absoluteString, "https://example.com/weather")
        XCTAssertEqual(answer.sources.first?.host, "example.com")
        XCTAssertTrue(WebLookup.context(for: page).contains("Title: Weather in Lisbon"))
        XCTAssertTrue(WebLookup.context(for: "q", results: [result]).contains("Sunny and 21°C"))
    }

    func testSourcesSkipRepeatsAndStripWWW() {
        let www = WebSearchResult(
            title: "A", url: URL(string: "https://www.example.com/a")!, snippet: ""
        )
        let source = WebSource(title: "A", url: URL(string: "https://www.example.com/a")!)
        XCTAssertEqual(source.host, "example.com")
        XCTAssertEqual(www.host, "example.com")
        let answer = WebAnswer(query: "q", results: [www], pages: [])
        XCTAssertEqual(answer.sources.map(\.url.absoluteString), ["https://www.example.com/a"])
    }

    @MainActor
    func testTalkModeLooksUpLookupQuestions() {
        XCTAssertTrue(TalkController.wantsLookup("look up the weather in Lisbon"))
        XCTAssertTrue(TalkController.wantsLookup("what is the latest iPhone"))
        XCTAssertFalse(TalkController.wantsLookup("tell me a bedtime story"))
        XCTAssertFalse(TalkController.wantsLookup("how are you doing"))
    }
}
