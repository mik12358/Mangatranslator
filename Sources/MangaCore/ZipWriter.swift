import Foundation

/// Minimal ZIP writer that stores entries without compression.
/// JPEG pages are already compressed, so "store" is what CBZ readers expect
/// and it keeps the writer small and dependency-free.
public final class ZipWriter {
    public enum ZipError: Error, Equatable {
        case alreadyFinished
        case tooLarge
        case duplicateName(String)
    }

    private struct Entry {
        let name: Data
        let crc: UInt32
        let size: UInt32
        let offset: UInt32
    }

    private let handle: FileHandle
    private var entries: [Entry] = []
    private var names = Set<String>()
    private var offset: UInt64 = 0
    private var finished = false
    private var closed = false
    private let dosTime: UInt16
    private let dosDate: UInt16

    /// Creates (or truncates) the file at `url`.
    public init(url: URL, date: Date = Date()) throws {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: 0)
        (dosTime, dosDate) = ZipWriter.dosDateTime(date)
    }

    deinit {
        if !closed { try? handle.close() }
    }

    public func add(name: String, contents: Data) throws {
        guard !finished else { throw ZipError.alreadyFinished }
        guard !names.contains(name) else { throw ZipError.duplicateName(name) }
        guard contents.count < Int(UInt32.max), offset < UInt64(UInt32.max) else { throw ZipError.tooLarge }
        names.insert(name)

        let nameData = Data(name.utf8)
        let crc = CRC32.checksum(contents)
        let size = UInt32(contents.count)

        var header = Data()
        header.appendLE32(0x0403_4b50)
        header.appendLE16(20)        // version needed
        header.appendLE16(0x0800)    // UTF-8 file names
        header.appendLE16(0)         // method: store
        header.appendLE16(dosTime)
        header.appendLE16(dosDate)
        header.appendLE32(crc)
        header.appendLE32(size)      // compressed size
        header.appendLE32(size)      // uncompressed size
        header.appendLE16(UInt16(nameData.count))
        header.appendLE16(0)         // extra length
        header.append(nameData)

        entries.append(Entry(name: nameData, crc: crc, size: size, offset: UInt32(offset)))
        try write(header)
        try write(contents)
    }

    /// Writes the central directory. The writer cannot be used afterwards.
    public func finish() throws {
        guard !finished else { throw ZipError.alreadyFinished }
        finished = true
        guard entries.count < Int(UInt16.max) else { throw ZipError.tooLarge }

        let directoryStart = offset
        var directory = Data()
        for entry in entries {
            directory.appendLE32(0x0201_4b50)
            directory.appendLE16(20)     // version made by
            directory.appendLE16(20)     // version needed
            directory.appendLE16(0x0800)
            directory.appendLE16(0)
            directory.appendLE16(dosTime)
            directory.appendLE16(dosDate)
            directory.appendLE32(entry.crc)
            directory.appendLE32(entry.size)
            directory.appendLE32(entry.size)
            directory.appendLE16(UInt16(entry.name.count))
            directory.appendLE16(0)      // extra
            directory.appendLE16(0)      // comment
            directory.appendLE16(0)      // disk number
            directory.appendLE16(0)      // internal attributes
            directory.appendLE32(0)      // external attributes
            directory.appendLE32(entry.offset)
            directory.append(entry.name)
        }
        try write(directory)
        guard offset < UInt64(UInt32.max) else { throw ZipError.tooLarge }

        var end = Data()
        end.appendLE32(0x0605_4b50)
        end.appendLE16(0)
        end.appendLE16(0)
        end.appendLE16(UInt16(entries.count))
        end.appendLE16(UInt16(entries.count))
        end.appendLE32(UInt32(directory.count))
        end.appendLE32(UInt32(directoryStart))
        end.appendLE16(0)
        try write(end)
        closed = true
        try handle.close()
    }

    private func write(_ data: Data) throws {
        try handle.write(contentsOf: data)
        offset += UInt64(data.count)
    }

    static func dosDateTime(_ date: Date) -> (UInt16, UInt16) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year: Int = max(1980, min(2107, c.year ?? 1980))
        let hour: Int = c.hour ?? 0
        let minute: Int = c.minute ?? 0
        let second: Int = c.second ?? 0
        let month: Int = c.month ?? 1
        let dayOfMonth: Int = c.day ?? 1
        let time: Int = (hour << 11) | (minute << 5) | (second / 2)
        let date: Int = ((year - 1980) << 9) | (month << 5) | dayOfMonth
        return (UInt16(time), UInt16(date))
    }
}

public enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var c = UInt32(index)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    public static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            for byte in buffer {
                crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

extension Data {
    mutating func appendLE16(_ value: UInt16) {
        append(contentsOf: [UInt8(value & 0xFF), UInt8(value >> 8)])
    }

    mutating func appendLE32(_ value: UInt32) {
        append(contentsOf: [
            UInt8(value & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8(value >> 24)
        ])
    }
}
