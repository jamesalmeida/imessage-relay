import Foundation

public struct Participant: Equatable {
    public var handle: String
    public var name: String?

    public init(handle: String, name: String?) {
        self.handle = handle
        self.name = name
    }
}

public struct OutboundDraft: Equatable {
    public var rowID: Int64
    public var guid: String
    public var service: String?
    public var senderHandle: String?
    public var senderName: String?
    public var text: String?
    public var dateRaw: Int64
    public var chatGUID: String?
    public var chatName: String?
    public var chatIdentifier: String?
    public var isGroup: Bool
    public var participants: [Participant]
    public var attachmentNames: [String]
    public var associatedMessageType: Int
    public var isFromMe: Bool
    public var replyToGUID: String?
    /// Bare GUID of the message a tapback targets.
    public var associatedMessageGUID: String?

    public init(
        rowID: Int64,
        guid: String,
        service: String? = nil,
        senderHandle: String? = nil,
        senderName: String? = nil,
        text: String? = nil,
        dateRaw: Int64 = 0,
        chatGUID: String? = nil,
        chatName: String? = nil,
        chatIdentifier: String? = nil,
        isGroup: Bool = false,
        participants: [Participant] = [],
        attachmentNames: [String] = [],
        associatedMessageType: Int = 0,
        isFromMe: Bool = false,
        replyToGUID: String? = nil,
        associatedMessageGUID: String? = nil
    ) {
        self.rowID = rowID
        self.guid = guid
        self.service = service
        self.senderHandle = senderHandle
        self.senderName = senderName
        self.text = text
        self.dateRaw = dateRaw
        self.chatGUID = chatGUID
        self.chatName = chatName
        self.chatIdentifier = chatIdentifier
        self.isGroup = isGroup
        self.participants = participants
        self.attachmentNames = attachmentNames
        self.associatedMessageType = associatedMessageType
        self.isFromMe = isFromMe
        self.replyToGUID = replyToGUID
        self.associatedMessageGUID = associatedMessageGUID
    }
}

public func makePayload(draft: OutboundDraft, detail: DetailLevel, timeZone: TimeZone) throws -> Data {
    let date = formatISO8601(dateFromAppleTimestamp(draft.dateRaw), timeZone: timeZone)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    if draft.isFromMe {
        return try encoder.encode(outgoingBody(draft: draft, detail: detail, date: date))
    }
    switch detail {
    case .ping:
        return try encoder.encode(PingBody(event: "message.received", detail_level: detail.rawValue, date: date))
    case .sender:
        let body = SenderBody(
            event: "message.received",
            detail_level: detail.rawValue,
            date: date,
            service: draft.service,
            sender: PersonBody(handle: draft.senderHandle, name: draft.senderName),
            chat: SenderChatBody(name: draft.chatName, is_group: draft.isGroup),
            attachment_count: draft.attachmentNames.count
        )
        return try encoder.encode(body)
    case .full:
        let body = FullBody(
            event: "message.received",
            detail_level: detail.rawValue,
            rowid: draft.rowID,
            guid: draft.guid,
            service: draft.service,
            sender: PersonBody(handle: draft.senderHandle, name: draft.senderName),
            chat: FullChatBody(
                guid: draft.chatGUID,
                name: draft.chatName,
                identifier: draft.chatIdentifier,
                is_group: draft.isGroup,
                participants: draft.participants.map { PersonBody(handle: $0.handle, name: $0.name) }
            ),
            date: date,
            text: draft.text,
            attachments: draft.attachmentNames.map(lastPathComponent).filter { !$0.isEmpty },
            associated_message_type: draft.associatedMessageType
        )
        return try encoder.encode(body)
    }
}

/// A sent message. The chat GUID, message GUID, reply target, and tapback target are
/// present at every detail level, because they are what lets the receiver match the
/// event to a conversation. Everything else follows the detail level.
private func outgoingBody(draft: OutboundDraft, detail: DetailLevel, date: String) -> OutgoingBody {
    var body = OutgoingBody(
        event: "message.sent",
        direction: "outgoing",
        detail_level: detail.rawValue,
        date: date,
        guid: draft.guid,
        chat: draft.chatGUID.map { OutgoingChatBody(guid: $0) },
        reply_to_guid: draft.replyToGUID,
        associated_message_type: draft.associatedMessageType,
        associated_message_guid: draft.associatedMessageGUID
    )
    if detail == .ping { return body }
    body.service = draft.service
    body.attachment_count = draft.attachmentNames.count
    body.chat = OutgoingChatBody(guid: draft.chatGUID, name: draft.chatName, is_group: draft.isGroup)
    if detail == .sender { return body }
    body.rowid = draft.rowID
    body.text = draft.text
    body.attachment_count = nil
    body.attachments = draft.attachmentNames.map(lastPathComponent).filter { !$0.isEmpty }
    body.chat?.identifier = draft.chatIdentifier
    body.chat?.participants = draft.participants.map { PersonBody(handle: $0.handle, name: $0.name) }
    return body
}

public func redactPayloadForDisplay(_ data: Data, showText: Bool) -> Data {
    guard !showText else { return data }
    guard var object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return data
    }
    if object["text"] is String {
        object["text"] = "[redacted]"
    }
    guard let rendered = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
        return data
    }
    return rendered
}

public func deliveryLog(rowID: Int64, service: String?, isGroup: Bool, sender: String?, status: Int) -> String {
    let serviceText = nilIfBlank(service) ?? "unknown"
    return "rowid=\(rowID) service=\(serviceText) is_group=\(isGroup) sender=\(maskHandle(sender ?? "")) status=\(status)"
}

/// A sent row's handle is the other person, so it is left out of the line altogether.
public func outgoingDeliveryLog(rowID: Int64, service: String?, isGroup: Bool, status: Int) -> String {
    let serviceText = nilIfBlank(service) ?? "unknown"
    return "rowid=\(rowID) service=\(serviceText) is_group=\(isGroup) direction=outgoing status=\(status)"
}

public func outgoingSkipLog(rowID: Int64, reason: String) -> String {
    "skipped outgoing rowid=\(rowID) reason=\(reason)"
}

public func otpSkipLog(rowID: Int64) -> String {
    "skipped otp rowid=\(rowID)"
}

private struct PingBody: Encodable {
    var event: String
    var detail_level: String
    var date: String
}

private struct PersonBody: Encodable {
    var handle: String?
    var name: String?
}

private struct SenderChatBody: Encodable {
    var name: String?
    var is_group: Bool
}

private struct SenderBody: Encodable {
    var event: String
    var detail_level: String
    var date: String
    var service: String?
    var sender: PersonBody
    var chat: SenderChatBody
    var attachment_count: Int
}

private struct FullChatBody: Encodable {
    var guid: String?
    var name: String?
    var identifier: String?
    var is_group: Bool
    var participants: [PersonBody]
}

private struct FullBody: Encodable {
    var event: String
    var detail_level: String
    var rowid: Int64
    var guid: String
    var service: String?
    var sender: PersonBody
    var chat: FullChatBody
    var date: String
    var text: String?
    var attachments: [String]
    var associated_message_type: Int
}

private struct OutgoingChatBody: Encodable {
    var guid: String?
    var name: String?
    var identifier: String?
    var is_group: Bool?
    var participants: [PersonBody]?
}

private struct OutgoingBody: Encodable {
    var event: String
    var direction: String
    var detail_level: String
    var date: String
    var guid: String
    var chat: OutgoingChatBody?
    var reply_to_guid: String?
    var associated_message_type: Int
    var associated_message_guid: String?
    var service: String?
    var attachment_count: Int?
    var rowid: Int64?
    var text: String?
    var attachments: [String]?
}
