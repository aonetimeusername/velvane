import Foundation

extension Data {
    init?(hexString: String) {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(hexString.count / 2)
        var i = hexString.startIndex
        while i < hexString.endIndex {
            guard let j = hexString.index(i, offsetBy: 2, limitedBy: hexString.endIndex),
                  let b = UInt8(hexString[i..<j], radix: 16) else { return nil }
            bytes.append(b); i = j
        }
        self.init(bytes)
    }

    mutating func appendBigEndian<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
}

/// QuickTime atoms: `[size: UInt32][type: 4 bytes][payload]`.
enum Atom {
    static func make(_ fourCC: String, _ payload: Data) -> Data {
        var d = Data(); d.appendBigEndian(UInt32(8 + payload.count)); d.append(contentsOf: Array(fourCC.utf8)); d.append(payload)
        return d
    }

    /// Key tables and metadata samples put a local key id in place of the fourCC.
    static func make(key: UInt32, _ payload: Data) -> Data {
        var d = Data(); d.appendBigEndian(UInt32(8 + payload.count)); d.appendBigEndian(key); d.append(payload)
        return d
    }
}
