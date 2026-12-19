import Foundation

/// One link from a web search.
struct WebSearchResult: Identifiable, Equatable, Hashable, Sendable {
    var id: String { url.absoluteString }
    let title: String
    let url: URL
    let snippet: String

    var host: String {
        let host = url.host ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// A page the assistant read on the web, kept with its reply as a source.
struct WebSource: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: String { url.absoluteString }
    var title: String
    var url: URL

    var host: String {
        let host = url.host ?? url.absoluteString
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// One page the browser read: its address, title and readable text.
struct WebPage: Equatable, Sendable {
    let url: URL
    let title: String
    let text: String

    var source: WebSource { WebSource(title: title, url: url) }
}

/// Why a web lookup failed, in words anyone can read.
enum WebLookupError: Error, LocalizedError {
    case emptyQuery
    case badAddress(String)
    case blocked(String)
    case nothingFound(String)
    case unreachable(String)

    var errorDescription: String? {
        switch self {
        case .emptyQuery:
            return "Type something to look up."
        case .badAddress(let text):
            return "\"\(text)\" is not a web address."
        case .blocked(let host):
            return "\(host) would not let the browser read the page. Open it in the browser and try a different result."
        case .nothingFound(let query):
            return "No web results for \"\(query)\". Try fewer or different words."
        case .unreachable(let reason):
            return "The browser could not reach the web. \(reason)"
        }
    }
}

/// What one lookup found: the search results and any pages the browser read.
struct WebAnswer: Sendable {
    let query: String
    let results: [WebSearchResult]
    let pages: [WebPage]

    /// Every place the answer came from, the pages read first.
    var sources: [WebSource] {
        var seen = Set<String>()
        var list: [WebSource] = []
        for page in pages {
            let key = page.url.absoluteString
            if seen.insert(key).inserted { list.append(page.source) }
        }
        for result in results {
            let key = result.url.absoluteString
            if seen.insert(key).inserted { list.append(WebSource(title: result.title, url: result.url)) }
        }
        return list
    }
}

/// Turns raw HTML into readable text and pulls search results out of a results page.
enum WebText {
    private struct Tag {
        let name: String
        let attributes: String
        let isClosing: Bool
        let isSelfClosing: Bool
    }

    private enum Token {
        case text(String)
        case tag(Tag)
    }

    /// The readable text of a fragment of HTML on one line, for titles and snippets.
    static func clean(_ html: String) -> String {
        let text = readableText(fromHTML: html)
        return text
            .split(whereSeparator: \.isNewline)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Decodes the HTML entities a page may use in its text.
    static func decode(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var output = ""
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character == "&" {
                let rest = text[index...].prefix(12)
                if let semicolon = rest.firstIndex(of: ";") {
                    let entity = String(text[text.index(after: index)..<semicolon])
                    if let decoded = decodeEntity(entity) {
                        output += decoded
                        index = text.index(after: semicolon)
                        continue
                    }
                }
            }
            output.append(character)
            index = text.index(after: index)
        }
        return output
    }

    private static func decodeEntity(_ entity: String) -> String? {
        if entity.hasPrefix("#") {
            let number = entity.dropFirst()
            let value: UInt32?
            if number.hasPrefix("x") || number.hasPrefix("X") {
                value = UInt32(number.dropFirst(), radix: 16)
            } else {
                value = UInt32(number)
            }
            guard let value, let scalar = Unicode.Scalar(value) else { return nil }
            return String(Character(scalar))
        }
        switch entity.lowercased() {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        case "nbsp": return " "
        case "ndash": return "–"
        case "mdash": return "—"
        case "hellip": return "…"
        case "lsquo": return "‘"
        case "rsquo": return "’"
        case "ldquo": return "“"
        case "rdquo": return "”"
        case "laquo": return "«"
        case "raquo": return "»"
        case "copy": return "©"
        case "reg": return "®"
        case "trade": return "™"
        case "middot": return "·"
        case "bull": return "•"
        case "deg": return "°"
        case "euro": return "€"
        case "pound": return "£"
        case "times": return "×"
        case "divide": return "÷"
        case "rarr": return "→"
        case "larr": return "←"
        case "uarr": return "↑"
        case "darr": return "↓"
        default: return nil
        }
    }

    private static func tokens(in html: String) -> [Token] {
        var result: [Token] = []
        var index = html.startIndex
        var textStart = index
        while index < html.endIndex {
            guard html[index] == "<" else {
                index = html.index(after: index)
                continue
            }
            if textStart < index {
                result.append(.text(String(html[textStart..<index])))
            }
            if html[index...].hasPrefix("<!--") {
                if let close = html.range(of: "-->", range: index..<html.endIndex) {
                    index = close.upperBound
                } else {
                    index = html.endIndex
                }
                textStart = index
                continue
            }
            var cursor = html.index(after: index)
            var quote: Character?
            var end: String.Index?
            while cursor < html.endIndex {
                let character = html[cursor]
                if let activeQuote = quote {
                    if character == activeQuote { quote = nil }
                } else if character == "\"" || character == "'" {
                    quote = character
                } else if character == ">" {
                    end = cursor
                    break
                }
                cursor = html.index(after: cursor)
            }
            guard let end else {
                result.append(.text(String(html[index...])))
                index = html.endIndex
                textStart = index
                break
            }
            let body = String(html[html.index(after: index)..<end])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !body.hasPrefix("!") && !body.hasPrefix("?") {
                let isClosing = body.hasPrefix("/")
                let trimmed = isClosing ? String(body.dropFirst()) : body
                let name = trimmed.prefix { !$0.isWhitespace && $0 != "/" }.lowercased()
                let attributes = trimmed.dropFirst(name.count).trimmingCharacters(in: .whitespacesAndNewlines)
                let selfClosing = attributes.hasSuffix("/") || ["br", "img", "meta", "link", "input", "hr", "source", "area", "base", "col", "embed", "param", "track", "wbr"].contains(name)
                if !name.isEmpty {
                    result.append(.tag(Tag(name: name, attributes: attributes, isClosing: isClosing, isSelfClosing: selfClosing)))
                }
            }
            index = html.index(after: end)
            textStart = index
        }
        if textStart < html.endIndex {
            result.append(.text(String(html[textStart...])))
        }
        return result
    }

    private static func attributes(in text: String) -> [String: String] {
        var result: [String: String] = [:]
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character.isWhitespace || character == "/" {
                index = text.index(after: index)
                continue
            }
            let nameStart = index
            while index < text.endIndex, !text[index].isWhitespace, text[index] != "=", text[index] != "/" {
                index = text.index(after: index)
            }
            let name = String(text[nameStart..<index]).lowercased()
            while index < text.endIndex, text[index].isWhitespace { index = text.index(after: index) }
            guard index < text.endIndex, text[index] == "=" else { continue }
            index = text.index(after: index)
            while index < text.endIndex, text[index].isWhitespace { index = text.index(after: index) }
            guard index < text.endIndex else { break }
            var value = ""
            if text[index] == "\"" || text[index] == "'" {
                let quote = text[index]
                index = text.index(after: index)
                let start = index
                while index < text.endIndex, text[index] != quote { index = text.index(after: index) }
                value = String(text[start..<index])
                if index < text.endIndex { index = text.index(after: index) }
            } else {
                let start = index
                while index < text.endIndex, !text[index].isWhitespace { index = text.index(after: index) }
                value = String(text[start..<index])
            }
            if !name.isEmpty { result[name] = value }
        }
        return result
    }

    /// The readable article text of a page: scripts, styles and menus removed, one
    /// paragraph per line, entities decoded and repeated spaces collapsed.
    static func readableText(fromHTML html: String) -> String {
        let skip: Set<String> = ["script", "style", "noscript", "svg", "template", "head", "canvas", "iframe"]
        let breaks: Set<String> = [
            "p", "div", "br", "li", "tr", "td", "th", "h1", "h2", "h3", "h4", "h5", "h6",
            "section", "article", "header", "footer", "aside", "blockquote", "pre", "ul", "ol",
            "table", "figure", "figcaption", "main", "nav", "hr", "dl", "dt", "dd",
        ]
        var output = ""
        var skipName: String?
        var skipDepth = 0
        for token in tokens(in: html) {
            switch token {
            case .text(let text):
                guard skipName == nil else { continue }
                output += decode(text)
            case .tag(let tag):
                if let name = skipName {
                    if tag.name == name {
                        skipDepth += tag.isClosing ? -1 : 1
                        if skipDepth <= 0 {
                            skipName = nil
                            skipDepth = 0
                            output += "\n"
                        }
                    }
                    continue
                }
                if !tag.isClosing, skip.contains(tag.name), !tag.isSelfClosing {
                    skipName = tag.name
                    skipDepth = 1
                    continue
                }
                if breaks.contains(tag.name) {
                    output += "\n"
                }
            }
        }
        let lines = output
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { line in
                line.split(whereSeparator: { $0.isWhitespace || $0 == "\u{00A0}" || $0 == "\u{200B}" || $0 == "\u{FEFF}" })
                    .joined(separator: " ")
            }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    /// The page's title, from `<title>` or the first heading.
    static func title(fromHTML html: String) -> String {
        var pageTitle = ""
        var heading = ""
        var collectingTitle = false
        var collectingHeading = false
        scan: for token in tokens(in: html) {
            switch token {
            case .text(let text):
                if collectingTitle {
                    pageTitle += text
                } else if collectingHeading && heading.isEmpty {
                    heading += text
                }
            case .tag(let tag):
                if tag.name == "title" {
                    if tag.isClosing {
                        if collectingTitle {
                            collectingTitle = false
                            if !clean(pageTitle).isEmpty { break scan }
                        }
                    } else {
                        collectingTitle = true
                    }
                } else if tag.name == "h1" && pageTitle.isEmpty {
                    collectingHeading = !tag.isClosing
                    if tag.isClosing, !clean(heading).isEmpty { break scan }
                }
            }
        }
        let cleaned = clean(pageTitle)
        return cleaned.isEmpty ? clean(heading) : cleaned
    }

    /// Turns a link from a results page into the address it points at. DuckDuckGo wraps
    /// links in a redirect; ads and scripts are skipped.
    static func resultLink(from raw: String) -> URL? {
        var href = decode(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !href.isEmpty else { return nil }
        if href.hasPrefix("//") { href = "https:" + href }
        guard let components = URLComponents(string: href) else { return nil }
        let host = components.host?.lowercased() ?? ""
        if host.hasSuffix("duckduckgo.com") {
            if components.path.hasPrefix("/l/") {
                guard let target = components.queryItems?.first(where: { $0.name == "uddg" })?.value,
                      let url = URL(string: target),
                      let scheme = url.scheme?.lowercased(),
                      scheme == "http" || scheme == "https",
                      url.host?.isEmpty == false else { return nil }
                return url
            }
            if components.path.hasPrefix("/y.js") { return nil }
        }
        guard let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              components.host?.isEmpty == false else { return nil }
        return components.url
    }

    /// Pulls the results out of a search results page.
    static func searchResults(fromHTML html: String, limit: Int = 6) -> [WebSearchResult] {
        let tokens = tokens(in: html)
        var results: [WebSearchResult] = []
        var index = 0
        while index < tokens.count, results.count < limit {
            guard case .tag(let tag) = tokens[index], !tag.isClosing else {
                index += 1
                continue
            }
            index += 1
            let tagAttributes = attributes(in: tag.attributes)
            let classes = tagAttributes["class"] ?? ""
            guard classes.contains("result__a") else { continue }
            let href = tagAttributes["href"] ?? ""
            var title = ""
            while index < tokens.count {
                let token = tokens[index]
                index += 1
                if case .tag(let closing) = token, closing.isClosing, closing.name == "a" { break }
                if case .text(let text) = token { title += text }
            }
            guard let url = resultLink(from: href) else { continue }
            let cleanTitle = clean(title)
            guard !cleanTitle.isEmpty else { continue }
            var snippet = ""
            var cursor = index
            while cursor < tokens.count {
                let token = tokens[cursor]
                guard case .tag(let next) = token, !next.isClosing else {
                    cursor += 1
                    continue
                }
                let nextAttributes = attributes(in: next.attributes)
                let nextClasses = nextAttributes["class"] ?? ""
                if nextClasses.contains("result__a") { break }
                cursor += 1
                if nextClasses.contains("result__snippet") {
                    var text = ""
                    while cursor < tokens.count {
                        let inner = tokens[cursor]
                        cursor += 1
                        if case .tag(let closing) = inner, closing.isClosing, closing.name == next.name { break }
                        if case .text(let piece) = inner { text += piece }
                    }
                    snippet = clean(text)
                    break
                }
            }
            results.append(WebSearchResult(title: cleanTitle, url: url, snippet: snippet))
        }
        return results
    }
}

/// The assistant's own browser: searches the web, reads pages and hands the text to
/// the chat and code models with their sources.
enum WebLookup {
    static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    static let maximumPageCharacters = 6000
    static let maximumExcerptCharacters = 1600

    static let guidance = """
    You have web results from the user's browser below. Use them to answer the question and point to the sources you relied on like [1]. \
    If the results do not answer the question, say so plainly instead of guessing.
    """

    private struct WikipediaResponse: Decodable {
        struct Query: Decodable { let search: [Item]? }
        struct Item: Decodable {
            let title: String
            let snippet: String
        }
        let query: Query?
    }

    /// Reads a typed address as a URL when it looks like one, so "example.com" opens
    /// directly while a question is searched for.
    static func address(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() {
            guard scheme == "http" || scheme == "https", url.host?.isEmpty == false else { return nil }
            return url
        }
        guard trimmed.contains("."), !trimmed.hasPrefix("."), !trimmed.hasSuffix(".") else { return nil }
        guard let url = URL(string: "https://" + trimmed), url.host?.isEmpty == false else { return nil }
        return url
    }

    /// Only web addresses open in the browser: no files, settings or app links.
    static func safeURL(_ url: URL) throws -> URL {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            throw WebLookupError.badAddress(url.absoluteString)
        }
        return url
    }

    /// Searches the web. DuckDuckGo's HTML results come first, with Wikipedia as a
    /// fallback when it blocks the request.
    static func search(_ query: String, limit: Int = 5) async throws -> [WebSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw WebLookupError.emptyQuery }
        var lastError: Error?
        do {
            let results = try await duckDuckGo(trimmed, limit: limit)
            if !results.isEmpty { return results }
        } catch {
            if error is CancellationError { throw error }
            lastError = error
        }
        do {
            let results = try await wikipedia(trimmed, limit: limit)
            if !results.isEmpty { return results }
        } catch {
            if error is CancellationError { throw error }
            if let current = lastError {
                lastError = current
            } else {
                lastError = error
            }
        }
        if let lastError, !(lastError is WebLookupError) {
            throw WebLookupError.unreachable(lastError.localizedDescription)
        }
        throw WebLookupError.nothingFound(trimmed)
    }

    /// Fetches a page and returns its title and readable text.
    static func page(_ url: URL) async throws -> WebPage {
        let safe = try safeURL(url)
        let raw = try await html(from: safe)
        let text = WebText.readableText(fromHTML: raw)
        let trimmed = String(text.prefix(maximumPageCharacters))
        guard !trimmed.isEmpty else {
            throw WebLookupError.unreachable("\(safe.host ?? "The page") has no readable text.")
        }
        let found = WebText.title(fromHTML: raw)
        let host = safe.host ?? safe.absoluteString
        return WebPage(url: safe, title: found.isEmpty ? host : found, text: trimmed)
    }

    /// Searches the web and reads the top pages so the model has real material to
    /// answer from, not just snippets.
    static func lookup(_ query: String, maxPages: Int = 2) async throws -> WebAnswer {
        let results = try await search(query, limit: 5)
        var pages: [WebPage] = []
        for result in results.prefix(maxPages) {
            if Task.isCancelled { throw CancellationError() }
            do {
                let loaded = try await page(result.url)
                if loaded.text.count > 80 { pages.append(loaded) }
            } catch {
                if Task.isCancelled || error is CancellationError { throw CancellationError() }
            }
        }
        return WebAnswer(query: query, results: results, pages: pages)
    }

    /// The text handed to the model in place of its question, with the results and
    /// the pages the browser read.
    static func context(for answer: WebAnswer) -> String {
        var lines: [String] = []
        lines.append("Web results for \"\(answer.query)\":")
        for (index, result) in answer.results.enumerated() {
            var entry = "[\(index + 1)] \(result.title)\n\(result.url.absoluteString)"
            if !result.snippet.isEmpty { entry += "\n\(result.snippet)" }
            lines.append(entry)
        }
        for (index, page) in answer.pages.enumerated() {
            let excerpt = String(page.text.prefix(maximumExcerptCharacters))
            lines.append("---\nPage \(index + 1): \(page.title)\n\(page.url.absoluteString)\n\(excerpt)")
        }
        return lines.joined(separator: "\n\n")
    }

    /// The text handed to the model for one open page in the browser.
    static func context(for page: WebPage, limit: Int = 4000) -> String {
        """
        Web page from the user's browser:
        Title: \(page.title)
        URL: \(page.url.absoluteString)

        \(String(page.text.prefix(limit)))
        """
    }

    /// The text handed to the model for a list of search results without pages.
    static func context(for query: String, results: [WebSearchResult]) -> String {
        var lines: [String] = ["Web results for \"\(query)\":"]
        for (index, result) in results.enumerated() {
            var entry = "[\(index + 1)] \(result.title)\n\(result.url.absoluteString)"
            if !result.snippet.isEmpty { entry += "\n\(result.snippet)" }
            lines.append(entry)
        }
        return lines.joined(separator: "\n\n")
    }

    // MARK: - Sources

    private static func duckDuckGo(_ query: String, limit: Int) async throws -> [WebSearchResult] {
        var components = URLComponents(string: "https://html.duckduckgo.com/html/")!
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = components.url else { throw WebLookupError.emptyQuery }
        let body = try await html(from: url)
        let results = WebText.searchResults(fromHTML: body, limit: limit)
        if results.isEmpty, body.localizedCaseInsensitiveContains("anomaly") {
            throw WebLookupError.blocked("DuckDuckGo")
        }
        return results
    }

    private static func wikipedia(_ query: String, limit: Int) async throws -> [WebSearchResult] {
        var components = URLComponents(string: "https://en.wikipedia.org/w/api.php")!
        components.queryItems = [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "list", value: "search"),
            URLQueryItem(name: "srsearch", value: query),
            URLQueryItem(name: "srlimit", value: String(limit)),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "origin", value: "*"),
        ]
        guard let url = components.url else { throw WebLookupError.nothingFound(query) }
        let payload = try await data(from: url)
        guard let response = try? JSONDecoder().decode(WikipediaResponse.self, from: payload),
              let items = response.query?.search, !items.isEmpty else {
            throw WebLookupError.nothingFound(query)
        }
        return items.compactMap { item in
            let encoded = item.title.replacingOccurrences(of: " ", with: "_")
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? item.title
            guard let url = URL(string: "https://en.wikipedia.org/wiki/\(encoded)") else { return nil }
            return WebSearchResult(title: item.title, url: url, snippet: WebText.clean(item.snippet))
        }
    }

    // MARK: - Network

    private static func request(for url: URL) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        return request
    }

    private static func data(from url: URL) async throws -> Data {
        let (payload, response) = try await URLSession.shared.data(for: request(for: url))
        guard let http = response as? HTTPURLResponse else { return payload }
        if http.statusCode == 403 || http.statusCode == 429 {
            throw WebLookupError.blocked(url.host ?? "The site")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw WebLookupError.unreachable("\(url.host ?? "The site") answered with \(http.statusCode).")
        }
        return payload
    }

    private static func html(from url: URL) async throws -> String {
        let payload = try await data(from: url)
        return String(decoding: payload.prefix(1_500_000), as: UTF8.self)
    }
}
