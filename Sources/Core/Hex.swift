import Foundation

enum Hex {
    static func encode(_ b: [UInt8]) -> String {
        let digits = Array("0123456789abcdef")
        var s = ""
        s.reserveCapacity(b.count * 2)
        for x in b {
            s.append(digits[Int(x >> 4)])
            s.append(digits[Int(x & 15)])
        }
        return s
    }

    static func decode(_ s: String) -> [UInt8]? {
        let chars = Array(s.utf8)
        if chars.count % 2 != 0 { return nil }
        func val(_ c: UInt8) -> UInt8? {
            switch c {
            case 48...57: return c - 48
            case 97...102: return c - 87
            case 65...70: return c - 55
            default: return nil
            }
        }
        var out = [UInt8]()
        out.reserveCapacity(chars.count / 2)
        var i = 0
        while i < chars.count {
            guard let a = val(chars[i]), let b = val(chars[i + 1]) else { return nil }
            out.append(a << 4 | b)
            i += 2
        }
        return out
    }
}

enum B64 {
    /// base64 استاندارد یا url-safe، با یا بدون padding
    static func decode(_ s: String) -> [UInt8]? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.count % 4 != 0 { t += "=" }
        guard let d = Data(base64Encoded: t) else { return nil }
        return [UInt8](d)
    }

    static func encodeURL(_ b: [UInt8]) -> String {
        Data(b).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

func be16(_ v: Int) -> [UInt8] { [UInt8((v >> 8) & 0xff), UInt8(v & 0xff)] }

func be64(_ v: UInt64) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: 8)
    var x = v
    for i in stride(from: 7, through: 0, by: -1) {
        out[i] = UInt8(x & 0xff)
        x >>= 8
    }
    return out
}

func readBE64(_ b: [UInt8], _ off: Int = 0) -> UInt64 {
    var v: UInt64 = 0
    for i in 0..<8 { v = (v << 8) | UInt64(b[off + i]) }
    return v
}
