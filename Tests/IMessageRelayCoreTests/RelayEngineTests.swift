import XCTest
@testable import IMessageRelayCore

final class RelayEngineTests: XCTestCase {
    func testFirstRunInitializesToMaxAndDoesNotFetchHistory() throws {
        let source = FakeSource(maxID: 100, messages: [message(1, text: "old")])
        let state = FakeState()
        let poster = FakePoster()
        let logs = LogBox()
        let engine = makeEngine(source: source, state: state, poster: poster, logs: logs)
        let outcome = try engine.runBatch()
        XCTAssertTrue(outcome.didInitializeHighWater)
        XCTAssertEqual(outcome.highWater, 100)
        XCTAssertEqual(state.value, 100)
        XCTAssertTrue(outcome.postedRowIDs.isEmpty)
        XCTAssertTrue(poster.bodies.isEmpty)
        XCTAssertTrue(source.fetchedAfter.isEmpty)
        XCTAssertTrue(logs.lines.contains { $0.contains("initialized high-water to 100") })
    }

    func testPostsInOrderAndStopsOnFailure() throws {
        let source = FakeSource(maxID: 3, messages: [message(1, text: "one"), message(2, text: "two"), message(3, text: "three")])
        let state = FakeState(value: 0)
        let poster = FakePoster()
        poster.failOnCall = 2
        let engine = makeEngine(source: source, state: state, poster: poster, detail: .full)
        let outcome = try engine.runBatch()
        XCTAssertEqual(outcome.postedRowIDs, [1])
        XCTAssertEqual(outcome.failedRowID, 2)
        XCTAssertEqual(outcome.failureSummary, "status=500")
        XCTAssertEqual(state.value, 1)
        XCTAssertEqual(poster.bodies.count, 1)
        let text = String(data: poster.bodies[0], encoding: .utf8)
        XCTAssertTrue(text?.contains("one") == true)
        XCTAssertFalse(text?.contains("two") == true)
    }

    func testOTPSkipAdvancesHighWaterAndDoesNotPostText() throws {
        let source = FakeSource(
            maxID: 6,
            messages: [
                message(5, text: "Your Apple ID code is 123456 pineapples"),
                message(6, text: "hello from a friend"),
            ]
        )
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let logs = LogBox()
        let engine = makeEngine(source: source, state: state, poster: poster, logs: logs, detail: .full)
        let outcome = try engine.runBatch()
        XCTAssertEqual(outcome.skippedOTPRowIDs, [5])
        XCTAssertEqual(outcome.postedRowIDs, [6])
        XCTAssertEqual(state.value, 6)
        XCTAssertEqual(poster.bodies.count, 1)
        let posted = String(data: poster.bodies[0], encoding: .utf8) ?? ""
        XCTAssertFalse(posted.contains("pineapples"))
        XCTAssertFalse(posted.contains("123456"))
        XCTAssertTrue(logs.lines.contains("skipped otp rowid=5"))
        XCTAssertFalse(logs.lines.joined(separator: "\n").contains("pineapples"))
        XCTAssertFalse(logs.lines.joined(separator: "\n").contains("123456"))
    }

    func testOTPThenFailureKeepsTheCodeAdvanced() throws {
        let source = FakeSource(
            maxID: 6,
            messages: [
                message(5, text: "Your verification code is 847291"),
                message(6, text: "after"),
            ]
        )
        let state = FakeState(value: 0)
        let poster = FakePoster()
        poster.failOnCall = 1
        let engine = makeEngine(source: source, state: state, poster: poster, detail: .full)
        let outcome = try engine.runBatch()
        XCTAssertEqual(outcome.skippedOTPRowIDs, [5])
        XCTAssertEqual(outcome.failedRowID, 6)
        XCTAssertEqual(state.value, 5)
        XCTAssertTrue(poster.bodies.isEmpty)
    }

    func testSkipCanBeDisabled() throws {
        let source = FakeSource(maxID: 2, messages: [message(2, text: "Your Uber code is 4921")])
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let engine = makeEngine(source: source, state: state, poster: poster, detail: .full, skip: false)
        let outcome = try engine.runBatch()
        XCTAssertEqual(outcome.postedRowIDs, [2])
        XCTAssertTrue(outcome.skippedOTPRowIDs.isEmpty)
        XCTAssertTrue(String(data: poster.bodies[0], encoding: .utf8)?.contains("4921") == true)
    }

    func testDatabaseOTPFlagSkipsWithoutKeywords() throws {
        var flagged = message(4, text: "see you at 7:30")
        flagged.otpFlagged = true
        let source = FakeSource(maxID: 4, messages: [flagged])
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let logs = LogBox()
        let engine = makeEngine(source: source, state: state, poster: poster, logs: logs)
        let outcome = try engine.runBatch()
        XCTAssertEqual(outcome.skippedOTPRowIDs, [4])
        XCTAssertTrue(poster.bodies.isEmpty)
        XCTAssertEqual(logs.lines.filter { $0.hasPrefix("skipped otp") }, ["skipped otp rowid=4"])
        XCTAssertFalse(logs.lines.joined(separator: "\n").contains("7:30"))
    }

    func testPingPayloadFromEngineOmitsText() throws {
        let source = FakeSource(maxID: 8, messages: [message(8, text: "UNIQUE_TEXT_TOKEN")])
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let engine = makeEngine(source: source, state: state, poster: poster, detail: .ping)
        _ = try engine.runBatch()
        let body = String(data: poster.bodies[0], encoding: .utf8) ?? ""
        XCTAssertFalse(body.contains("UNIQUE_TEXT_TOKEN"))
        XCTAssertFalse(body.contains("sender"))
        XCTAssertTrue(body.contains("\"detail_level\":\"ping\""))
    }

    func testAttributedBodyIsUsedWhenTextIsNull() throws {
        var stored = message(3, text: nil)
        stored.attributedBody = helloArchive()
        let source = FakeSource(maxID: 3, messages: [stored])
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let engine = makeEngine(source: source, state: state, poster: poster, detail: .full)
        _ = try engine.runBatch()
        XCTAssertTrue(String(data: poster.bodies[0], encoding: .utf8)?.contains("Hello") == true)
    }

    func testDryRunDoesNotPostOrSave() throws {
        let source = FakeSource(maxID: 4, messages: [message(4, text: "secret-text")])
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let engine = makeEngine(source: source, state: state, poster: poster, detail: .full, dryRun: true)
        let outcome = try engine.runBatch()
        XCTAssertEqual(outcome.payloads.count, 1)
        XCTAssertTrue(poster.bodies.isEmpty)
        XCTAssertEqual(state.value, 0)
        XCTAssertTrue(String(data: outcome.payloads[0], encoding: .utf8)?.contains("secret-text") == true)
    }

    func testBackfillSelectsTheLastNIncoming() throws {
        let source = FakeSource(
            maxID: 30,
            messages: [message(10, text: "old"), message(20, text: "mid"), message(30, text: "new")]
        )
        let state = FakeState()
        let poster = FakePoster()
        let engine = makeEngine(source: source, state: state, poster: poster, detail: .full, backfill: 2)
        let first = try engine.runBatch()
        XCTAssertEqual(first.postedRowIDs, [20, 30])
        let second = try engine.runBatch()
        XCTAssertTrue(second.postedRowIDs.isEmpty)
        XCTAssertEqual(poster.bodies.count, 2)
    }

    func testStateSaveFailureDoesNotRepost() throws {
        let source = FakeSource(maxID: 2, messages: [message(1, text: "one"), message(2, text: "two")])
        let state = FakeState(value: 0)
        state.remainingFailures = 1
        let poster = FakePoster()
        let engine = makeEngine(source: source, state: state, poster: poster, detail: .full)
        let first = try engine.runBatch()
        XCTAssertEqual(first.failureSummary, "error=state")
        XCTAssertEqual(poster.bodies.count, 1)
        XCTAssertEqual(state.value, 0)
        let second = try engine.runBatch()
        XCTAssertEqual(second.postedRowIDs, [2])
        XCTAssertEqual(state.value, 2)
        XCTAssertEqual(poster.bodies.count, 2)
        XCTAssertTrue(String(data: poster.bodies[0], encoding: .utf8)?.contains("one") == true)
        XCTAssertTrue(String(data: poster.bodies[1], encoding: .utf8)?.contains("two") == true)
    }

    func testFailureLogDoesNotContainWebhookSecrets() throws {
        let source = FakeSource(maxID: 1, messages: [message(1, text: "hello")])
        let state = FakeState(value: 0)
        let poster = FakePoster()
        poster.failOnCall = 1
        let logs = LogBox()
        var config = baseConfig(detail: .ping, skip: true)
        config = RelayConfig(
            webhookURL: URL(string: "https://example.com/hook?token=unit-test-query")!,
            authorizationHeader: "Bearer unit-test-header",
            pollSeconds: 3,
            skipOneTimeCodes: true,
            detailLevel: .ping
        )
        let engine = RelayEngine(
            source: source,
            contacts: FakeNames(),
            state: state,
            poster: poster,
            config: config,
            timeZone: TimeZone(secondsFromGMT: 0)!,
            logger: { logs.lines.append($0) }
        )
        let outcome = try engine.runBatch()
        XCTAssertEqual(poster.authorizations, ["Bearer unit-test-header"])
        let blob = logs.lines.joined(separator: "\n") + (outcome.failureSummary ?? "")
        XCTAssertFalse(blob.contains("unit-test-query"))
        XCTAssertFalse(blob.contains("unit-test-header"))
        XCTAssertFalse(blob.contains("example.com"))
    }

    func testShouldContinueStopsTheBatch() throws {
        let source = FakeSource(
            maxID: 3,
            messages: [message(1, text: "one"), message(2, text: "two"), message(3, text: "three")]
        )
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let engine = makeEngine(source: source, state: state, poster: poster, detail: .full)
        engine.shouldContinue = { poster.bodies.count < 1 }
        let outcome = try engine.runBatch()
        XCTAssertEqual(outcome.postedRowIDs, [1])
        XCTAssertEqual(poster.bodies.count, 1)
        XCTAssertEqual(state.value, 1)
    }

    func testRetryDelayIsBounded() {
        XCTAssertEqual(retryDelaySeconds(attempt: 1), 1)
        XCTAssertEqual(retryDelaySeconds(attempt: 3), 4)
        XCTAssertEqual(retryDelaySeconds(attempt: 20), 300)
    }

    func testSenderDetailResolvesNameAndSkipsParticipants() throws {
        let source = FakeSource(
            maxID: 1,
            messages: [message(1, text: "secret-text", handle: "+14155550100", chat: ChatSnapshot(
                guid: "c",
                name: "Family",
                identifier: "c",
                isGroup: true,
                participantHandles: ["other-handle"]
            ))]
        )
        let names = FakeNames(map: ["+14155550100": "Test Person", "other-handle": "Hidden"])
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let engine = RelayEngine(
            source: source,
            contacts: names,
            state: state,
            poster: poster,
            config: baseConfig(detail: .sender, skip: true),
            timeZone: TimeZone(secondsFromGMT: 0)!,
            logger: { _ in }
        )
        _ = try engine.runBatch()
        let body = String(data: poster.bodies[0], encoding: .utf8) ?? ""
        XCTAssertTrue(body.contains("Test Person"))
        XCTAssertFalse(body.contains("secret-text"))
        XCTAssertFalse(body.contains("other-handle"))
        XCTAssertFalse(body.contains("Hidden"))
        XCTAssertGreaterThan(names.refreshes, 0)
    }

    // MARK: Sent messages

    func testSentRowsAreNotReadWhileTheOptionIsOff() throws {
        let source = FakeSource(
            maxID: 3,
            messages: [message(1, text: "in"), sent(2, text: "SENT_TOKEN"), sent(3, text: "SENT_TOKEN")]
        )
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let logs = LogBox()
        let engine = makeEngine(source: source, state: state, poster: poster, logs: logs, detail: .full)
        let outcome = try engine.runBatch()
        XCTAssertEqual(outcome.postedRowIDs, [1])
        XCTAssertTrue(outcome.skippedOutgoingRowIDs.isEmpty)
        XCTAssertEqual(source.outgoingRequests, [false, false])
        XCTAssertEqual(poster.bodies.count, 1)
        XCTAssertFalse(String(data: poster.bodies[0], encoding: .utf8)?.contains("SENT_TOKEN") == true)
        XCTAssertFalse(logs.lines.contains { $0.contains("outgoing") })
        // The mark still passes the sent rows, by row id alone.
        XCTAssertEqual(state.value, 3)
        XCTAssertEqual(outcome.highWater, 3)
    }

    func testTurningTheOptionOnDoesNotForwardEarlierSentRows() throws {
        let source = FakeSource(maxID: 3, messages: [message(1, text: "in"), sent(2), sent(3)])
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let off = makeEngine(source: source, state: state, poster: poster)
        XCTAssertEqual(try off.runBatch().postedRowIDs, [1])
        XCTAssertEqual(state.value, 3)

        // The app builds a new engine for each poll, so the mark in the state file is all that carries over.
        let on = makeEngine(source: source, state: state, poster: poster, outgoing: true)
        XCTAssertTrue(try on.runBatch().postedRowIDs.isEmpty)
        XCTAssertEqual(poster.bodies.count, 1)

        source.messages.append(sent(4))
        source.maxID = 4
        XCTAssertEqual(try on.runBatch().postedRowIDs, [4])
        XCTAssertEqual(state.value, 4)
        XCTAssertEqual(try object(poster.bodies[1])["event"] as? String, "message.sent")
    }

    func testTheMarkStopsBeforeAnIncomingRowThatArrivedAfterTheFetch() throws {
        let source = FakeSource(maxID: 2, messages: [sent(1), sent(2)])
        // An incoming row lands between the incoming fetch and the row-id skip.
        source.onFetch = { source in
            source.messages.append(self.message(3, text: "late"))
            source.messages.append(self.sent(4))
            source.maxID = 4
            source.onFetch = nil
        }
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let engine = makeEngine(source: source, state: state, poster: poster)
        XCTAssertTrue(try engine.runBatch().postedRowIDs.isEmpty)
        XCTAssertEqual(state.value, 2)
        XCTAssertEqual(try engine.runBatch().postedRowIDs, [3])
        XCTAssertEqual(state.value, 4)
    }

    func testSentRowsAreForwardedInRowOrderAsMessageSent() throws {
        let chat = ChatSnapshot(guid: "iMessage;-;+14155550100", identifier: "+14155550100")
        var reply = sent(2, text: "SENT_TOKEN", chat: chat)
        reply.replyToGUID = "g1"
        let source = FakeSource(
            maxID: 3,
            messages: [message(1, text: "in", chat: chat), reply, message(3, text: "again", chat: chat)]
        )
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let logs = LogBox()
        let engine = makeEngine(source: source, state: state, poster: poster, logs: logs, outgoing: true)
        let outcome = try engine.runBatch()
        XCTAssertEqual(outcome.postedRowIDs, [1, 2, 3])
        XCTAssertEqual(source.outgoingRequests.first, true)
        XCTAssertEqual(state.value, 3)

        let incoming = try object(poster.bodies[0])
        XCTAssertEqual(Set(incoming.keys), ["date", "detail_level", "event"])
        XCTAssertEqual(incoming["event"] as? String, "message.received")

        let outgoing = try object(poster.bodies[1])
        XCTAssertEqual(
            Set(outgoing.keys),
            ["associated_message_type", "chat", "date", "detail_level", "direction", "event", "guid", "reply_to_guid"]
        )
        XCTAssertEqual(outgoing["event"] as? String, "message.sent")
        XCTAssertEqual(outgoing["direction"] as? String, "outgoing")
        XCTAssertEqual(outgoing["guid"] as? String, "g2")
        XCTAssertEqual(outgoing["reply_to_guid"] as? String, "g1")
        XCTAssertEqual(outgoing["chat"] as? [String: String], ["guid": "iMessage;-;+14155550100"])
        XCTAssertFalse(String(data: poster.bodies[1], encoding: .utf8)?.contains("SENT_TOKEN") == true)

        XCTAssertTrue(logs.lines.contains("rowid=2 service=iMessage is_group=false direction=outgoing status=204"))
        let blob = logs.lines.joined(separator: "\n")
        XCTAssertFalse(blob.contains("SENT_TOKEN"))
        XCTAssertEqual(logs.lines.filter { $0.contains("sender=") }.count, 2)
    }

    func testSentRowAtFullCarriesTextButNoSender() throws {
        let chat = ChatSnapshot(
            guid: "chat-guid",
            name: "Family",
            identifier: "chat-id",
            isGroup: true,
            participantHandles: ["+14155550100"]
        )
        let source = FakeSource(maxID: 1, messages: [sent(1, text: "SENT_TOKEN", chat: chat)])
        let names = FakeNames(map: ["+14155550100": "Test Person"])
        let poster = FakePoster()
        let engine = RelayEngine(
            source: source,
            contacts: names,
            state: FakeState(value: 0),
            poster: poster,
            config: baseConfig(detail: .full, skip: true, outgoing: true),
            timeZone: TimeZone(secondsFromGMT: 0)!,
            logger: { _ in }
        )
        _ = try engine.runBatch()
        let body = try object(poster.bodies[0])
        XCTAssertEqual(body["text"] as? String, "SENT_TOKEN")
        XCTAssertNil(body["sender"])
        let participants = (body["chat"] as? [String: Any])?["participants"] as? [[String: String]]
        XCTAssertEqual(participants, [["handle": "+14155550100", "name": "Test Person"]])
    }

    func testEachSentRowIsPostedOnceEvenWhenTheRowChangesLater() throws {
        let source = FakeSource(maxID: 1, messages: [sent(1, text: "first draft")])
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let engine = makeEngine(source: source, state: state, poster: poster, detail: .full, outgoing: true)
        XCTAssertEqual(try engine.runBatch().postedRowIDs, [1])
        // An edit, a delivery receipt, and a read receipt all rewrite the same row.
        source.messages[0].plainText = "edited"
        source.messages[0].dateRaw = 99
        XCTAssertTrue(try engine.runBatch().postedRowIDs.isEmpty)
        XCTAssertTrue(try engine.runBatch().postedRowIDs.isEmpty)
        XCTAssertEqual(poster.bodies.count, 1)
    }

    func testFailedPostOfASentRowIsRetriedAndNotSkipped() throws {
        let source = FakeSource(maxID: 2, messages: [sent(1), message(2, text: "in")])
        let state = FakeState(value: 0)
        let poster = FakePoster()
        poster.failOnCall = 1
        let engine = makeEngine(source: source, state: state, poster: poster, outgoing: true)
        let failed = try engine.runBatch()
        XCTAssertEqual(failed.failedRowID, 1)
        XCTAssertEqual(state.value, 0)
        poster.failOnCall = nil
        XCTAssertEqual(try engine.runBatch().postedRowIDs, [1, 2])
    }

    func testSentTapbackCarriesItsTargetAndCanBeTurnedOff() throws {
        var tapback = sent(1, text: "Loved “hi”")
        tapback.associatedMessageType = 2000
        tapback.associatedMessageGUID = "p:0/TARGET-GUID"
        let source = FakeSource(maxID: 2, messages: [tapback, sent(2)])

        let included = FakePoster()
        let on = makeEngine(source: source, state: FakeState(value: 0), poster: included, outgoing: true)
        XCTAssertEqual(try on.runBatch().postedRowIDs, [1, 2])
        let body = try object(included.bodies[0])
        XCTAssertEqual((body["associated_message_type"] as? NSNumber)?.intValue, 2000)
        XCTAssertEqual(body["associated_message_guid"] as? String, "TARGET-GUID")
        XCTAssertNil(try object(included.bodies[1])["associated_message_guid"])

        let excluded = FakePoster()
        let state = FakeState(value: 0)
        let logs = LogBox()
        let off = makeEngine(
            source: source, state: state, poster: excluded, logs: logs, outgoing: true, tapbacks: false
        )
        let outcome = try off.runBatch()
        XCTAssertEqual(outcome.skippedOutgoingRowIDs, [1])
        XCTAssertEqual(outcome.postedRowIDs, [2])
        XCTAssertEqual(state.value, 2)
        XCTAssertTrue(logs.lines.contains("skipped outgoing rowid=1 reason=tapback"))
    }

    func testDirectScopeSkipsSentRowsInGroupChats() throws {
        let group = ChatSnapshot(guid: "group", isGroup: true, participantHandles: ["a", "b"])
        let direct = ChatSnapshot(guid: "dm", isGroup: false)
        let source = FakeSource(
            maxID: 4,
            messages: [
                sent(1, chat: group),
                sent(2, chat: direct),
                message(3, text: "group incoming", chat: group),
                sent(4),
            ]
        )
        let state = FakeState(value: 0)
        let poster = FakePoster()
        let logs = LogBox()
        let engine = makeEngine(
            source: source, state: state, poster: poster, logs: logs, outgoing: true, chats: .direct
        )
        let outcome = try engine.runBatch()
        XCTAssertEqual(outcome.skippedOutgoingRowIDs, [1])
        // Incoming group messages are untouched by the scope, and a row with no chat is not treated as a group.
        XCTAssertEqual(outcome.postedRowIDs, [2, 3, 4])
        XCTAssertTrue(logs.lines.contains("skipped outgoing rowid=1 reason=group"))
        XCTAssertEqual(state.value, 4)
    }

    func testOneTimeCodeFilterAlsoCoversSentRows() throws {
        let source = FakeSource(maxID: 1, messages: [sent(1, text: "Your verification code is 847291")])
        let poster = FakePoster()
        let engine = makeEngine(
            source: source, state: FakeState(value: 0), poster: poster, detail: .full, outgoing: true
        )
        let outcome = try engine.runBatch()
        XCTAssertEqual(outcome.skippedOTPRowIDs, [1])
        XCTAssertTrue(poster.bodies.isEmpty)
    }

    private func object(_ data: Data) throws -> [String: Any] {
        try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }

    private func makeEngine(
        source: FakeSource,
        state: FakeState,
        poster: FakePoster,
        logs: LogBox = LogBox(),
        detail: DetailLevel = .ping,
        skip: Bool = true,
        dryRun: Bool = false,
        backfill: Int? = nil,
        outgoing: Bool = false,
        tapbacks: Bool = true,
        chats: OutgoingChatScope = .all
    ) -> RelayEngine {
        RelayEngine(
            source: source,
            contacts: FakeNames(),
            state: state,
            poster: poster,
            config: baseConfig(detail: detail, skip: skip, outgoing: outgoing, tapbacks: tapbacks, chats: chats),
            options: RunOptions(backfill: backfill, dryRun: dryRun),
            timeZone: TimeZone(secondsFromGMT: 0)!,
            logger: { logs.lines.append($0) }
        )
    }

    private func baseConfig(
        detail: DetailLevel,
        skip: Bool,
        outgoing: Bool = false,
        tapbacks: Bool = true,
        chats: OutgoingChatScope = .all
    ) -> RelayConfig {
        RelayConfig(
            webhookURL: URL(string: "https://example.com/hook")!,
            authorizationHeader: "Bearer unit-test-header",
            pollSeconds: 3,
            skipOneTimeCodes: skip,
            detailLevel: detail,
            includeOutgoing: outgoing,
            outgoingTapbacks: tapbacks,
            outgoingChats: chats
        )
    }

    private func message(
        _ rowID: Int64,
        text: String?,
        handle: String = "+14155550100",
        chat: ChatSnapshot? = nil
    ) -> StoredMessage {
        StoredMessage(
            rowID: rowID,
            guid: "g\(rowID)",
            service: "iMessage",
            senderHandle: handle,
            plainText: text,
            dateRaw: 0,
            chat: chat
        )
    }

    private func sent(_ rowID: Int64, text: String? = "sent", chat: ChatSnapshot? = nil) -> StoredMessage {
        var stored = message(rowID, text: text, chat: chat)
        stored.isFromMe = true
        return stored
    }

    private func helloArchive() -> Data {
        var data = Data([0x04, 0x0B])
        data.append(contentsOf: "streamtyped".utf8)
        data.append(contentsOf: [0x81, 0xE8, 0x03, 0x84, 0x01, 0x40, 0x84, 0x84, 0x84, 0x12])
        data.append(contentsOf: "NSAttributedString".utf8)
        data.append(contentsOf: [0x00, 0x84, 0x84, 0x08])
        data.append(contentsOf: "NSObject".utf8)
        data.append(contentsOf: [0x00, 0x85, 0x92, 0x84, 0x84, 0x84, 0x08])
        data.append(contentsOf: "NSString".utf8)
        data.append(contentsOf: [0x01, 0x94, 0x84, 0x01, 0x2B, 0x05])
        data.append(contentsOf: "Hello".utf8)
        data.append(contentsOf: [0x86, 0x84, 0x02, 0x69, 0x49, 0x01, 0x05, 0x92])
        return data
    }
}

private final class FakeSource: MessageSource {
    var maxID: Int64
    var messages: [StoredMessage]
    var fetchedAfter: [Int64] = []
    var outgoingRequests: [Bool] = []
    var onFetch: ((FakeSource) -> Void)?

    init(maxID: Int64, messages: [StoredMessage]) {
        self.maxID = maxID
        self.messages = messages
    }

    func maximumRowID() throws -> Int64 { maxID }

    func incomingRowID(fromEnd offset: Int) throws -> Int64? {
        let incoming = messages.filter { !$0.isFromMe }.map(\.rowID).sorted(by: >)
        guard offset >= 0, offset < incoming.count else { return nil }
        return incoming[offset]
    }

    func oldestIncomingRowID() throws -> Int64? {
        messages.filter { !$0.isFromMe }.map(\.rowID).min()
    }

    func messages(after rowID: Int64, limit: Int, includeOutgoing: Bool) throws -> [StoredMessage] {
        fetchedAfter.append(rowID)
        outgoingRequests.append(includeOutgoing)
        let rows = messages
            .filter { (includeOutgoing || !$0.isFromMe) && $0.rowID > rowID }
            .sorted { $0.rowID < $1.rowID }
            .prefix(limit)
        onFetch?(self)
        return Array(rows)
    }

    func rowIDBeforeNextIncoming(after rowID: Int64) throws -> Int64 {
        if let next = messages.filter({ !$0.isFromMe && $0.rowID > rowID }).map(\.rowID).min() {
            return next - 1
        }
        return max(maxID, messages.map(\.rowID).max() ?? 0)
    }
}

private final class FakeState: HighWaterStoring {
    var value: Int64?
    var remainingFailures: Int

    init(value: Int64? = nil, remainingFailures: Int = 0) {
        self.value = value
        self.remainingFailures = remainingFailures
    }

    func load() throws -> Int64? { value }

    func save(_ rowID: Int64) throws {
        if remainingFailures > 0 {
            remainingFailures -= 1
            throw HighWaterError.io("full")
        }
        value = rowID
    }
}

private final class FakePoster: WebhookPosting {
    var bodies: [Data] = []
    var authorizations: [String?] = []
    var failOnCall: Int?

    func post(body: Data, url: URL, authorization: String?) throws -> Int {
        authorizations.append(authorization)
        let call = bodies.count + 1
        if failOnCall == call {
            throw WebhookError.status(500)
        }
        bodies.append(body)
        return 204
    }
}

private final class FakeNames: NameResolving {
    var map: [String: String]
    var refreshes = 0

    init(map: [String: String] = [:]) {
        self.map = map
    }

    func refreshIfNeeded(now: Date) { refreshes += 1 }

    func name(for handle: String) -> String? { map[handle] }
}

private final class LogBox {
    var lines: [String] = []
}
