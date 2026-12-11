import Foundation

// Serial, transport-free text-trigger handshake. The owner must establish USB
// provenance and build allowedSlots from freshly read A1 bindings. A returned
// slot authorizes routing through that session's existing text ticket only.
struct HostTextHandshake {
    struct Request {
        let token: UUID
        let slot: Int
        let bytes: [UInt8]
    }

    private struct Pending {
        let token = UUID()
        let slot: Int
        let deadline: TimeInterval
        var requestTaken = false
        var acknowledged = false
        var executionSeen = false
    }

    private let allowedSlots: Set<Int>
    private let finalReportIDs: Set<UInt8>
    private let timeout: TimeInterval
    private var pending: Pending?
    private var latchedNotification: Int?
    private var lastTime: TimeInterval?
    private var active = true

    // Report 3 is corroborated by the target USB text handshake. Report 5
    // remains an explicit option for the separately identified legacy path.
    init(allowedSlots: Set<Int>, finalReportIDs: Set<UInt8> = [3],
         timeout: TimeInterval = 0.35) throws {
        guard allowedSlots.allSatisfy({ (0..<126).contains($0) }),
              !finalReportIDs.isEmpty, finalReportIDs.isSubset(of: [3, 5]),
              timeout.isFinite, timeout > 0 else {
            throw HardwareError(message: "文本握手参数无效。")
        }
        self.allowedSlots = allowedSlots
        self.finalReportIDs = finalReportIDs
        self.timeout = timeout
    }

    mutating func stop() {
        active = false
        pending = nil
        latchedNotification = nil
    }

    private mutating func fail(_ message: String) throws -> Never {
        stop()
        throw HardwareError(message: message)
    }

    private mutating func check(_ now: TimeInterval) throws {
        guard active else { throw HardwareError(message: "文本握手已失效。") }
        guard now.isFinite, now >= 0, lastTime.map({ now >= $0 }) ?? true else {
            try fail("文本握手时钟无效。")
        }
        lastTime = now
        if let pending, now >= pending.deadline {
            try fail("文本触发确认超时，请重新启用文本服务。")
        }
    }

    // Call for input from the bound device only, after checking the callback's
    // report ID agrees with fullReport[0]. Releases never dispatch or cancel a
    // pending handshake; they only permit a subsequent physical notification.
    mutating func receive(fullReport: [UInt8], now: TimeInterval) throws -> Int? {
        try check(now)
        if fullReport == [3, 0, 0] {
            latchedNotification = nil
            return nil
        }
        if fullReport.count == 3, fullReport[0] == 3,
           fullReport[2] == 0x0C, fullReport[1] < 126 {
            let slot = Int(fullReport[1])
            if let pending {
                guard pending.slot == slot else {
                    try fail("文本确认期间收到另一按键，已停止文本服务。")
                }
                return nil
            }
            guard allowedSlots.contains(slot), latchedNotification != slot else { return nil }
            latchedNotification = slot
            pending = Pending(slot: slot, deadline: now + timeout)
            return nil
        }
        guard let id = fullReport.first, finalReportIDs.contains(id),
              (id == 3 && fullReport.count == 3) || (id == 5 && fullReport.count == 9),
              fullReport[2] == 7, fullReport[1] < 126,
              var current = pending else { return nil }
        guard current.slot == Int(fullReport[1]) else {
            try fail("文本执行事件与待确认按键不一致。")
        }
        guard current.requestTaken else { return nil }
        // Even an early final report cannot dispatch before its ACK is sent
        // and validated. Keep it while exchange pumps its nested run loop.
        current.executionSeen = true
        pending = current
        return consumeIfReady()
    }

    // The owner drains this outside the HID callback. Taking is one-shot;
    // retransmission and multiple queued confirmations are not supported.
    mutating func takeRequest(now: TimeInterval) throws -> Request? {
        try check(now)
        guard var current = pending, !current.requestTaken else { return nil }
        current.requestTaken = true
        pending = current
        return Request(token: current.token, slot: current.slot,
                       bytes: try CherryPacket.chunk(0x27, offset: 0, length: 1, data: [1]))
    }

    // Called only after exchange returns a reply. The packet is independently
    // checked here so a foreign, stale or malformed completion cannot dispatch.
    mutating func complete(_ request: Request, reply: [UInt8], now: TimeInterval) throws -> Int? {
        try check(now)
        guard var current = pending, current.requestTaken, !current.acknowledged,
              current.token == request.token, current.slot == request.slot,
              request.bytes == (try CherryPacket.chunk(0x27, offset: 0, length: 1, data: [1])) else {
            try fail("文本触发确认凭据无效。")
        }
        do {
            try CherryPacket.validate(reply, request: request.bytes)
            guard reply[4..<7].elementsEqual(request.bytes[4..<7]) else {
                throw HardwareError(message: "文本触发确认回复的长度或偏移不匹配。")
            }
        } catch {
            stop()
            throw error
        }
        current.acknowledged = true
        pending = current
        return consumeIfReady()
    }

    private mutating func consumeIfReady() -> Int? {
        guard let current = pending, current.acknowledged, current.executionSeen else { return nil }
        pending = nil
        return current.slot
    }
}
