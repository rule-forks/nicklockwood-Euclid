internal import Byte
internal import Geomview_OFF
internal import Stanford_PLY
internal import Wavefront_OBJ
internal import _D_Systems_STL

protocol ModelError: Swift.Error {
    var isCancellation: Bool { get }
}

extension `3DSystems`.STL.Error: ModelError {
    var isCancellation: Bool { self == .cancelled }
}

extension Stanford.PLY.Error: ModelError {
    var isCancellation: Bool { self == .cancelled }
}

extension Geomview.OFF.Error: ModelError {
    var isCancellation: Bool { reason == .cancelled }
}

extension Wavefront.OBJ.File.Error: ModelError {
    var isCancellation: Bool { reason == .cancelled }
}

func readingModel<Result>(_ body: () throws -> Result) throws -> Result {
    do {
        return try body()
    } catch let error as any ModelError {
        guard error.isCancellation else { throw Mesh.IOError("\(error)") }
        throw CancellationError()
    }
}

func readModel<Result>(_ body: () throws -> Result) throws -> Result? {
    do {
        return try readingModel(body)
    } catch is Mesh.IOError {
        return nil
    }
}

extension String {
    func formatBytes(lowercasingKeywords: Bool = false) -> [Byte] {
        var source = self
        return source.withUTF8 { text in
            var bytes = [Byte]()
            bytes.reserveCapacity(text.count)
            var isKeyword = true
            var index = 0
            while index < text.count {
                var byte = text[index]
                var length = 1
                switch byte {
                case 0x0B, 0x0C: byte = 0x0A

                case 0x0D:
                    byte = 0x0A
                    if index + 1 < text.count, text[index + 1] == 0x0A { length = 2 }

                case 0xC2 where text[index + 1] == 0x85:
                    byte = 0x0A
                    length = 2

                case 0xE2 where text[index + 1] == 0x80 && text[index + 2] & 0xFE == 0xA8:
                    byte = 0x0A
                    length = 3

                default: break
                }
                if lowercasingKeywords {
                    if byte == 0x0A {
                        isKeyword = true
                    } else if isKeyword, byte == 0x20 || byte == 0x09 {
                        isKeyword = bytes.last.map { [0x0A, 0x20, 0x09].contains($0.bitPattern) } ?? true
                    } else if isKeyword, (0x41...0x5A).contains(byte) {
                        byte += 0x20
                    }
                }
                bytes.append(Byte(bitPattern: byte))
                index += length
            }
            return bytes
        }
    }

    init(formatBytes bytes: ArraySlice<Byte>) {
        self = bytes.withUnsafeBytes { String(decoding: $0, as: UTF8.self) }
    }
}
