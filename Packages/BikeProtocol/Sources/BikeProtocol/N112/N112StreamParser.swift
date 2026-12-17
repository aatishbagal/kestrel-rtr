public enum N112ParseEvent: Hashable, Sendable {
    case record(N112Record)
    case unparsed([UInt8])
}

// Accepts 5501 notifications of any size, keeps an incomplete trailing record until the next chunk,
// and never guesses a resync: an unknown lead byte turns everything buffered into one unparsed event.
public struct N112StreamParser: Sendable {
    private var buffer: [UInt8] = []

    public init() {}

    public var pendingByteCount: Int { buffer.count }

    public mutating func consume(_ chunk: some Sequence<UInt8>) -> [N112ParseEvent] {
        buffer.append(contentsOf: chunk)
        var events: [N112ParseEvent] = []
        var start = 0
        while start < buffer.count {
            guard let tag = N112Tag(rawValue: buffer[start]) else {
                events.append(.unparsed(Array(buffer[start...])))
                buffer.removeAll()
                return events
            }
            let end = start + tag.recordLength
            guard end <= buffer.count else { break }
            events.append(.record(N112Record(tag: tag, bytes: Array(buffer[start..<end]))))
            start = end
        }
        buffer.removeFirst(start)
        return events
    }

    // Offsets in chunk that hold unique ID payload bytes, including the part of a record that started in an
    // earlier chunk or continues in the next one. Call it before consume(_:) with the same chunk.
    public func uniqueIDOffsets(in chunk: [UInt8]) -> [Int] {
        let stream = buffer + chunk
        var offsets: [Int] = []
        var start = 0
        while start < stream.count, let tag = N112Tag(rawValue: stream[start]) {
            if tag == .uniqueID {
                let payload = (start + 1)..<min(start + tag.recordLength, stream.count)
                offsets += payload.filter { $0 >= buffer.count }.map { $0 - buffer.count }
            }
            start += tag.recordLength
        }
        return offsets
    }

    public mutating func reset() {
        buffer.removeAll()
    }
}
