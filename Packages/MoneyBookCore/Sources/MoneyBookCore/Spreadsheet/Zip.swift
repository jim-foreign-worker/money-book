import Compression
import Foundation

/// .xlsx(=zip) 처리를 위한 최소 zip 구현. 외부 의존성을 두지 않으려고 직접 구현했다.
/// 읽기: 비압축(stored)·deflate. 쓰기: 비압축(stored). ZIP64·암호화는 지원하지 않는다.
public enum ZipError: Error, Equatable {
    case notZip
    case unsupported(String)
    case corrupt(String)
}

public struct ZipReader {
    public struct Entry: Sendable {
        public let name: String
        let method: UInt16
        let compressedSize: Int
        let uncompressedSize: Int
        let localHeaderOffset: Int
    }

    /// 압축 폭탄 방지: 항목 하나의 최대 크기.
    public static let maxEntrySize = 200 * 1024 * 1024

    private let bytes: [UInt8]
    public let entries: [Entry]

    public init(data: Data) throws {
        let bytes = [UInt8](data)
        self.bytes = bytes
        guard bytes.count >= 22 else { throw ZipError.notZip }

        var eocd = -1
        var position = bytes.count - 22
        let lowest = max(0, bytes.count - 22 - 65_535)
        while position >= lowest {
            if bytes[position] == 0x50, bytes[position + 1] == 0x4B, bytes[position + 2] == 0x05, bytes[position + 3] == 0x06 {
                eocd = position
                break
            }
            position -= 1
        }
        guard eocd >= 0 else { throw ZipError.notZip }

        let count = Int(try Self.u16(bytes, eocd + 10))
        var offset = Int(try Self.u32(bytes, eocd + 16))
        if offset == 0xFFFF_FFFF { throw ZipError.unsupported("ZIP64") }

        var entries: [Entry] = []
        for _ in 0..<count {
            guard try Self.u32(bytes, offset) == 0x0201_4B50 else { throw ZipError.corrupt("central directory") }
            let method = try Self.u16(bytes, offset + 10)
            let compressed = Int(try Self.u32(bytes, offset + 20))
            let uncompressed = Int(try Self.u32(bytes, offset + 24))
            let nameLength = Int(try Self.u16(bytes, offset + 28))
            let extraLength = Int(try Self.u16(bytes, offset + 30))
            let commentLength = Int(try Self.u16(bytes, offset + 32))
            let localOffset = Int(try Self.u32(bytes, offset + 42))
            guard offset + 46 + nameLength <= bytes.count else { throw ZipError.corrupt("name") }
            let name = String(decoding: bytes[(offset + 46)..<(offset + 46 + nameLength)], as: UTF8.self)
            entries.append(Entry(name: name, method: method, compressedSize: compressed,
                                 uncompressedSize: uncompressed, localHeaderOffset: localOffset))
            offset += 46 + nameLength + extraLength + commentLength
        }
        self.entries = entries
    }

    public func data(for name: String) throws -> Data? {
        guard let entry = entries.first(where: { $0.name == name }) else { return nil }
        guard entry.uncompressedSize <= Self.maxEntrySize else { throw ZipError.unsupported("too large") }

        let header = entry.localHeaderOffset
        guard try Self.u32(bytes, header) == 0x0403_4B50 else { throw ZipError.corrupt("local header") }
        let start = header + 30 + Int(try Self.u16(bytes, header + 26)) + Int(try Self.u16(bytes, header + 28))
        guard start + entry.compressedSize <= bytes.count else { throw ZipError.corrupt("data") }
        let source = Array(bytes[start..<(start + entry.compressedSize)])

        switch entry.method {
        case 0:
            return Data(source)
        case 8:
            guard entry.uncompressedSize > 0 else { return Data() }
            var output = [UInt8](repeating: 0, count: entry.uncompressedSize)
            let written = source.withUnsafeBufferPointer { src in
                output.withUnsafeMutableBufferPointer { dst in
                    compression_decode_buffer(dst.baseAddress!, entry.uncompressedSize,
                                              src.baseAddress!, entry.compressedSize, nil, COMPRESSION_ZLIB)
                }
            }
            guard written == entry.uncompressedSize else { throw ZipError.corrupt("inflate") }
            return Data(output)
        default:
            throw ZipError.unsupported("method \(entry.method)")
        }
    }

    private static func u16(_ b: [UInt8], _ i: Int) throws -> UInt16 {
        guard i >= 0, i + 2 <= b.count else { throw ZipError.corrupt("offset") }
        return UInt16(b[i]) | UInt16(b[i + 1]) << 8
    }

    private static func u32(_ b: [UInt8], _ i: Int) throws -> UInt32 {
        guard i >= 0, i + 4 <= b.count else { throw ZipError.corrupt("offset") }
        return UInt32(b[i]) | UInt32(b[i + 1]) << 8 | UInt32(b[i + 2]) << 16 | UInt32(b[i + 3]) << 24
    }
}

public struct ZipWriter {
    private var files: [(name: String, data: Data)] = []

    public init() {}

    public mutating func add(_ name: String, data: Data) {
        files.append((name, data))
    }

    public mutating func add(_ name: String, text: String) {
        add(name, data: Data(text.utf8))
    }

    public func finalize() -> Data {
        var out: [UInt8] = []
        var central: [UInt8] = []
        let dosDate: UInt16 = (0 << 9) | (1 << 5) | 1  // 1980-01-01

        for file in files {
            let name = Array(file.name.utf8)
            let crc = CRC32.checksum(file.data)
            let size = UInt32(file.data.count)
            let offset = UInt32(out.count)

            out.le32(0x0403_4B50); out.le16(20); out.le16(0x0800); out.le16(0)
            out.le16(0); out.le16(dosDate); out.le32(crc); out.le32(size); out.le32(size)
            out.le16(UInt16(name.count)); out.le16(0)
            out += name
            out += file.data

            central.le32(0x0201_4B50); central.le16(20); central.le16(20); central.le16(0x0800); central.le16(0)
            central.le16(0); central.le16(dosDate); central.le32(crc); central.le32(size); central.le32(size)
            central.le16(UInt16(name.count)); central.le16(0); central.le16(0); central.le16(0); central.le16(0)
            central.le32(0); central.le32(offset)
            central += name
        }

        let centralOffset = UInt32(out.count)
        out += central
        out.le32(0x0605_4B50); out.le16(0); out.le16(0)
        out.le16(UInt16(files.count)); out.le16(UInt16(files.count))
        out.le32(UInt32(central.count)); out.le32(centralOffset); out.le16(0)
        return Data(out)
    }
}

enum CRC32 {
    static let table: [UInt32] = (0..<256).map { i in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func checksum(_ data: Data) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for byte in data { c = table[Int((c ^ UInt32(byte)) & 0xFF)] ^ (c >> 8) }
        return c ^ 0xFFFF_FFFF
    }
}

private extension Array where Element == UInt8 {
    mutating func le16(_ v: UInt16) { append(UInt8(v & 0xFF)); append(UInt8(v >> 8)) }
    mutating func le32(_ v: UInt32) { for shift in stride(from: 0, to: 32, by: 8) { append(UInt8((v >> UInt32(shift)) & 0xFF)) } }
}
