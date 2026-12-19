import XCTest
@testable import Stardive

final class TalkStreamSpeechTests: XCTestCase {
    func testSentencesComeOutAsSoonAsTheyAreComplete() {
        var stream = TalkSentenceStream()
        XCTAssertEqual(stream.append("Hello there. How are"), ["Hello there."])
        XCTAssertEqual(stream.append(" you doing? Great"), ["How are you doing?"])
        XCTAssertEqual(stream.append("!"), ["Great!"])
        XCTAssertNil(stream.finish())
    }

    func testTheLastSentenceIsSpokenWhenTheReplyEnds() {
        var stream = TalkSentenceStream()
        XCTAssertEqual(stream.append("One. Two"), ["One."])
        XCTAssertEqual(stream.finish(), "Two")
        XCTAssertNil(stream.finish())
        var empty = TalkSentenceStream()
        XCTAssertNil(empty.finish())
    }

    func testThinkingIsNeverSpoken() {
        var stream = TalkSentenceStream()
        XCTAssertEqual(stream.append("<think>let me think"), [])
        XCTAssertEqual(stream.append(" about it</think>Hi friend. By"), ["Hi friend."])
        XCTAssertEqual(stream.finish(), "By")
    }

    func testASplitThinkingTagIsStillRecognised() {
        var stream = TalkSentenceStream()
        XCTAssertEqual(stream.append("<thi"), [])
        XCTAssertEqual(stream.append("nk>secret plan</think>Hello."), [])
        XCTAssertEqual(stream.finish(), "Hello.")
    }

    func testUnclosedThinkingIsNotSpoken() {
        var stream = TalkSentenceStream()
        XCTAssertEqual(stream.append("<think>still thinking"), [])
        XCTAssertNil(stream.finish())
    }

    func testDecimalsAndEllipsesStayInOneSentence() {
        var stream = TalkSentenceStream()
        XCTAssertEqual(stream.append("Pi is 3.14. Nice..."), ["Pi is 3.14."])
        XCTAssertEqual(stream.append(" Really?"), ["Nice...", "Really?"])
        XCTAssertNil(stream.finish())
    }

    func testNewlinesEndSentences() {
        var stream = TalkSentenceStream()
        XCTAssertEqual(stream.append("First line\nSecond line\n"), ["First line", "Second line"])
        XCTAssertNil(stream.finish())
    }

    func testMarkdownIsStrippedBeforeSpeaking() {
        var stream = TalkSentenceStream()
        XCTAssertEqual(stream.append("**Hello** _world_!"), ["Hello world!"])
        XCTAssertEqual(TalkSentenceStream.speakable("  # Title\n  with   spaces  "), "Title with spaces")
    }

    func testShortRepliesWaitForMoreText() {
        var stream = TalkSentenceStream()
        XCTAssertEqual(stream.append("Hi"), [])
        XCTAssertEqual(stream.append(" there."), [])
        XCTAssertEqual(stream.finish(), "Hi there.")
    }

    func testEchoOfTheVoiceIsRecognised() {
        XCTAssertTrue(TalkEcho.isEcho(of: "The weather in Lisbon is sunny.", heard: "the weather"))
        XCTAssertTrue(TalkEcho.isEcho(of: "Set a timer for 5 minutes.", heard: "timer for 5"))
        XCTAssertTrue(TalkEcho.isEcho(of: "One two three", heard: "two three"))
        XCTAssertTrue(TalkEcho.isEcho(of: "Anything", heard: "   "))
        XCTAssertFalse(TalkEcho.isEcho(of: "The weather in Lisbon is sunny.", heard: "what about Porto"))
        XCTAssertFalse(TalkEcho.isEcho(of: "One two three", heard: "two one"))
        XCTAssertFalse(TalkEcho.isEcho(of: "", heard: "stop"))
    }
}
