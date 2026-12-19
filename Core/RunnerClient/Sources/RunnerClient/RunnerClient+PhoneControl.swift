import Foundation
import StardiveProtocol

extension RunnerClient: PhoneControl {
    /// Reads the screen: the visible element tree (`page_source{visible_only: true}`) and, when
    /// `includeImage` is true, a JPEG at one pixel per point fetched at the same time. Elements are
    /// chosen, labelled and numbered as `ElementList` describes. `capturedAt` is when the requests
    /// were sent.
    public func observe(includeImage: Bool) async throws -> Observation {
        let sentAt = Date()
        async let page = call("page_source", ["visible_only": true])
        let jpeg = includeImage ? try await screenshot() : nil
        let tree = try await page
        guard let source = tree["source"]?.stringValue else {
            throw RunnerError.invalidResponse("page_source returned no tree text")
        }
        let nodes = PageSource.parse(source)
        let screen = try await screen(root: nodes.first { $0.kind == "Application" })
        return Observation(
            jpeg: jpeg, width: screen.width, height: screen.height,
            elements: ElementList.elements(from: nodes, screen: screen),
            appBundleID: tree["bundle_id"]?.stringValue ?? "",
            keyboardVisible: tree["keyboard"]?["visible"]?.boolValue ?? nodes.contains { $0.kind == "Keyboard" },
            capturedAt: sentAt)
    }

    /// Sends one action and returns as soon as the runner has performed it. Every gesture passes
    /// `settle: false`: the agent loop decides when the screen has settled.
    ///
    /// - `tap(element:)` taps the centre of that element's listed (on-screen) frame in `observation`.
    /// - `enter` sends the focused field's Return, Search or Send key through `type`'s `submit`.
    /// - `swipe` up and down page through content, as the runner advises (`page`, a precise
    ///   screenful with no momentum); up means the finger moves up, so it reveals what is below.
    ///   Left and right swipe across the middle of the screen, over 60% of its width.
    /// - `open(app:)` tries every bundle id the name can mean — `AppAliases` first, then what
    ///   `resolve_app` finds, preferring an app opened on this device before and an exact name
    ///   match — and launches each until one opens. A name that is itself a bundle id, or that
    ///   opens nothing, ends with the runner's refusal. A locked phone opens no app: then this
    ///   throws `phoneLocked`.
    /// - `wait` sleeps here without calling the runner, for at most a day; NaN or a negative number
    ///   of seconds returns at once.
    ///
    /// - Throws: `RunnerError.unknownElement` for a number `observation` does not list,
    ///   `RunnerError.phoneLocked` for `open` on a locked phone, and `RunnerError.notAPhoneAction`
    ///   for `confirm`, `say` and `done`.
    public func perform(_ action: Action, decidedFrom observation: Observation) async throws {
        switch action {
        case .tap, .tapPoint:
            try await tap([try point(of: action, in: observation)])
        case .type(let text):
            _ = try await call("type", ["text": .string(text), "settle": false])
        case .enter:
            _ = try await call("type", ["text": "", "submit": true, "settle": false])
        case .swipe(let direction):
            try await swipe(direction, width: observation.width, height: observation.height)
        case .home:
            _ = try await call("home")
        case .open(let app):
            try await open(app)
        case .wait(let seconds):
            try await Task.sleep(nanoseconds: Self.nanoseconds(waiting: seconds))
        case .confirm:
            throw RunnerError.notAPhoneAction("confirm")
        case .say:
            throw RunnerError.notAPhoneAction("say")
        case .done:
            throw RunnerError.notAPhoneAction("done")
        }
    }

    /// How long `wait` sleeps for `seconds` a model asked for: nothing for NaN or a negative number,
    /// and at most a day, so any value (`wait inf` included) converts to nanoseconds without trapping.
    static func nanoseconds(waiting seconds: Double) -> UInt64 {
        guard seconds > 0 else { return 0 }
        return UInt64(min(seconds, 86_400) * 1_000_000_000)
    }

    private func screenshot() async throws -> Data {
        let shot = try await call("screenshot", ["format": "jpeg", "scale": 1, "quality": 0.5])
        guard let encoded = shot["data"]?.stringValue, let jpeg = Data(base64Encoded: encoded) else {
            throw RunnerError.invalidResponse("screenshot returned no base64 image data")
        }
        return jpeg
    }

    /// Sends all the taps in one `tap_points` call, in order.
    ///
    /// - Throws: `RunnerError.unknownElement` for a number `observation` does not list and
    ///   `RunnerError.notAPhoneAction` for anything that is not a tap, before any tap is sent.
    public func perform(taps: [Action], decidedFrom observation: Observation) async throws {
        try await tap(try taps.map { try point(of: $0, in: observation) })
    }

    /// Where a tap lands: the centre of the element's listed (on-screen) frame, or the point given.
    private func point(of action: Action, in observation: Observation) throws -> (x: Double, y: Double) {
        switch action {
        case .tap(let index):
            guard let element = observation.element(index) else {
                throw RunnerError.unknownElement(index, listed: observation.elements.count)
            }
            return (element.centerX, element.centerY)
        case .tapPoint(let x, let y):
            return (x, y)
        default:
            throw RunnerError.notAPhoneAction("\(action) among taps")
        }
    }

    /// Taps the points in order. `tap_points` is Stardive's addition to the runner: bare touches
    /// in one request, with none of the screen reads its `tap` makes around every touch (what is
    /// under the point, system alerts, the app in front), which cost more than the touch. This
    /// client reads the screen itself before and after. A runner without it gets `tap` calls.
    private func tap(_ points: [(x: Double, y: Double)]) async throws {
        guard !points.isEmpty else { return }
        if !lacksTapPoints {
            do {
                _ = try await call("tap_points", ["points": .array(points.map { .array([.number($0.x), .number($0.y)]) })])
                return
            } catch RunnerError.rpc(code: Self.methodNotFound, message: _) {
                lacksTapPoints = true
            }
        }
        for point in points {
            _ = try await call("tap", ["x": .number(point.x), "y": .number(point.y), "settle": false])
        }
    }

    /// JSON-RPC's code for a method the server does not have.
    private static let methodNotFound = -32601

    private func swipe(_ direction: SwipeDirection, width: Double, height: Double) async throws {
        switch direction {
        case .up:
            _ = try await call("page", ["direction": "down", "settle": false])
        case .down:
            _ = try await call("page", ["direction": "up", "settle": false])
        case .left, .right:
            let startX = direction == .left ? width * 0.8 : width * 0.2
            _ = try await call("swipe", ["direction": .string(direction.rawValue), "x": .number(startX),
                                         "y": .number(height / 2), "distance": .number(width * 0.6),
                                         "settle": false])
        }
    }

    /// Opens the app by name: every bundle id it can mean, best first, until one of them opens.
    ///
    /// A name is not a bundle id. `resolve_app` finds one, but its answer can be a different app
    /// than the user meant, or the other store's twin of it, so `AppAliases` goes first and each
    /// candidate is proved by `launch_app`, which fails for an app that is not installed. A
    /// locked phone throws at once: no candidate can open until it is unlocked.
    private func open(_ name: String) async throws {
        var ids = await bundleIDs(forApp: name)
        if ids.isEmpty { ids = [name] }
        var refusal: RunnerError?
        for id in ids {
            do {
                try await launch(bundleID: id)
                return
            } catch RunnerError.phoneLocked {
                throw RunnerError.phoneLocked
            } catch let error as RunnerError {
                refusal = error
            }
        }
        throw refusal ?? RunnerError.rpc(code: -32000, message: "Could not open '\(name)'")
    }

    /// Every bundle id `name` can mean, best first: known names from `AppAliases`, then what
    /// `resolve_app` finds — apps opened on this device before first, then an exact name match,
    /// then a partial one. Duplicates are dropped, so no app is tried twice.
    private func bundleIDs(forApp name: String) async -> [String] {
        var ids = AppAliases.bundleIDs(for: name)
        let apps = (try? await call("resolve_app", ["text": .string(name)]))?["apps"]?.arrayValue ?? []
        let found = apps.enumerated().sorted { rank($0.element, term: name) < rank($1.element, term: name) }.map(\.element)
        for app in found {
            guard let id = app["bundle_id"]?.stringValue, !id.isEmpty, !ids.contains(id) else { continue }
            ids.append(id)
        }
        return ids
    }

    /// How good one `resolve_app` result is, low first: opened on this device, then an exact
    /// name match, then a partial one.
    private func rank(_ app: JSONValue, term: String) -> Int {
        if app["source"]?.stringValue == "opened_here" { return 0 }
        guard let name = app["name"]?.stringValue else { return 2 }
        return name.caseInsensitiveCompare(term) == .orderedSame ? 1 : 2
    }

    /// Opens the app. The runner reports a refused open as a wrong or missing bundle id, which is
    /// also what it says on a locked phone; so after a refusal this asks `is_locked`, and throws
    /// `phoneLocked` when it is. Any other failure, or a failed check, is passed on as it came.
    private func launch(_ bundleID: String) async throws {
        do {
            _ = try await call("launch_app", ["bundle_id": .string(bundleID)])
        } catch let refusal as RunnerError {
            guard case .rpc = refusal else { throw refusal }
            guard (try? await call("is_locked"))?["locked"]?.boolValue == true else { throw refusal }
            throw RunnerError.phoneLocked
        }
    }

}
