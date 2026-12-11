import Compression
import Foundation

// Ride samples are stored as a "KRS1" header followed by an LZFSE stream of a columnar
// little-endian layout: sample count, every timestamp, every presence mask, then one column
// per field holding only the values that are present. Blobs without the header are the
// JSON + LZFSE format written by builds before 0.4.0 and are still read.
nonisolated enum RideSampleCodec {
    enum CodecError: Error {
        case streamUnavailable
        case corruptStream
        case malformedPayload
    }

    private static let header = Data("KRS1".utf8)
    private static let bufferSize = 64 * 1024

    // The order of these fields is part of the stored format. Append new fields; never reorder.
    private static let doubleFields: [any WritableKeyPath<RideSample, Double?> & Sendable] = [
        \.latitude, \.longitude, \.gpsSpeed, \.course, \.horizontalAccuracy, \.altitude,
        \.bikeSpeed, \.leanAngle, \.longitudinalG, \.lateralG,
    ]
    private static let integerFields: [any WritableKeyPath<RideSample, Int?> & Sendable] = [
        \.rpm, \.gear, \.heartRate,
    ]

    static func compress(_ samples: [RideSample]) throws -> Data {
        var writer = ByteWriter()
        writer.write(UInt32(samples.count))
        for sample in samples {
            writer.write(sample.timestamp.timeIntervalSinceReferenceDate)
        }
        for sample in samples {
            writer.write(presenceMask(of: sample))
        }
        for field in doubleFields {
            for value in samples.compactMap({ $0[keyPath: field] }) {
                writer.write(value)
            }
        }
        for field in integerFields {
            for value in samples.compactMap({ $0[keyPath: field] }) {
                writer.write(Int64(value))
            }
        }
        return try header + process(writer.data, operation: COMPRESSION_STREAM_ENCODE)
    }

    static func decompress(_ data: Data) throws -> [RideSample] {
        guard data.starts(with: header) else {
            return try decompressLegacy(data)
        }
        var reader = ByteReader(data: try process(data.dropFirst(header.count), operation: COMPRESSION_STREAM_DECODE))
        let count = Int(try reader.read(UInt32.self))
        var samples = try (0..<count).map { _ in
            RideSample(timestamp: Date(timeIntervalSinceReferenceDate: try reader.read(Double.self)))
        }
        let masks = try (0..<count).map { _ in try reader.read(UInt16.self) }
        for (bit, field) in doubleFields.enumerated() {
            for index in samples.indices where masks[index] & 1 << bit != 0 {
                samples[index][keyPath: field] = try reader.read(Double.self)
            }
        }
        for (offset, field) in integerFields.enumerated() {
            let bit = doubleFields.count + offset
            for index in samples.indices where masks[index] & 1 << bit != 0 {
                samples[index][keyPath: field] = Int(try reader.read(Int64.self))
            }
        }
        guard reader.isAtEnd else { throw CodecError.malformedPayload }
        return samples
    }

    private static func presenceMask(of sample: RideSample) -> UInt16 {
        var mask: UInt16 = 0
        for (bit, field) in doubleFields.enumerated() where sample[keyPath: field] != nil {
            mask |= 1 << bit
        }
        for (offset, field) in integerFields.enumerated() where sample[keyPath: field] != nil {
            mask |= 1 << (doubleFields.count + offset)
        }
        return mask
    }

    private static func decompressLegacy(_ data: Data) throws -> [RideSample] {
        let decoded = try (data as NSData).decompressed(using: .lzfse) as Data
        return try JSONDecoder().decode([RideSample].self, from: decoded)
    }

    private static func process(_ input: Data, operation: compression_stream_operation) throws -> Data {
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, operation, COMPRESSION_LZFSE) == COMPRESSION_STATUS_OK else {
            throw CodecError.streamUnavailable
        }
        defer { compression_stream_destroy(stream) }

        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }

        var output = Data()
        try input.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
            stream.pointee.src_ptr = source.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer(buffer)
            stream.pointee.src_size = source.count
            while true {
                stream.pointee.dst_ptr = buffer
                stream.pointee.dst_size = bufferSize
                let status = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = bufferSize - stream.pointee.dst_size
                output.append(buffer, count: produced)
                switch status {
                case COMPRESSION_STATUS_END:
                    return
                case COMPRESSION_STATUS_OK where produced > 0 || stream.pointee.src_size > 0:
                    continue
                default:
                    throw CodecError.corruptStream
                }
            }
        }
        return output
    }
}

nonisolated private struct ByteWriter {
    private(set) var data = Data()

    mutating func write<Value: FixedWidthInteger>(_ value: Value) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    mutating func write(_ value: Double) {
        write(value.bitPattern)
    }
}

nonisolated private struct ByteReader {
    let data: Data
    private var offset = 0

    init(data: Data) {
        self.data = Data(data)
    }

    var isAtEnd: Bool {
        offset == data.count
    }

    mutating func read<Value: FixedWidthInteger>(_ type: Value.Type) throws -> Value {
        let size = MemoryLayout<Value>.size
        guard offset + size <= data.count else { throw RideSampleCodec.CodecError.malformedPayload }
        var value = Value.zero
        withUnsafeMutableBytes(of: &value) { destination in
            _ = data.copyBytes(to: destination, from: offset..<offset + size)
        }
        offset += size
        return Value(littleEndian: value)
    }

    mutating func read(_ type: Double.Type) throws -> Double {
        Double(bitPattern: try read(UInt64.self))
    }
}
