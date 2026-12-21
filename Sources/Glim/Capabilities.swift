import Foundation

enum Capabilities {
    static func parse(_ text: String) -> [Int: [Int]] {
        let scalars = Array(text.unicodeScalars)
        guard let body = findVCPBody(in: scalars) else { return [:] }

        var result: [Int: [Int]] = [:]
        var index = body.lowerBound
        while index < body.upperBound {
            skipWhitespace(in: scalars, range: index..<body.upperBound, index: &index)
            guard index < body.upperBound else { break }

            if scalars[index] == "(" {
                guard let skipped = balancedBodyRange(in: scalars, openParen: index, end: body.upperBound) else {
                    break
                }
                index = skipped.upperBound + 1
                continue
            }

            if scalars[index] == ")" {
                index += 1
                continue
            }

            let tokenStart = index
            while index < body.upperBound
                && !scalars[index].properties.isWhitespace
                && scalars[index] != "("
                && scalars[index] != ")" {
                index += 1
            }
            let code = parseHexByte(scalars[tokenStart..<index])
            skipWhitespace(in: scalars, range: index..<body.upperBound, index: &index)

            if index < body.upperBound && scalars[index] == "(" {
                guard let listRange = balancedBodyRange(in: scalars, openParen: index, end: body.upperBound) else {
                    break
                }
                index = listRange.upperBound + 1
                guard let code else { continue }
                if let values = parseValueList(in: scalars, range: listRange) {
                    merge(code: code, values: values, into: &result)
                }
            } else if let code {
                merge(code: code, values: [], into: &result)
            }
        }
        return result
    }

    private static func findVCPBody(in scalars: [UnicodeScalar]) -> Range<Int>? {
        var index = 0
        while index < scalars.count {
            if isIdentifierScalar(scalars[index]) {
                let start = index
                while index < scalars.count && isIdentifierScalar(scalars[index]) {
                    index += 1
                }
                let name = scalars[start..<index]
                skipWhitespace(in: scalars, range: index..<scalars.count, index: &index)
                if index < scalars.count && scalars[index] == "(" {
                    if isVCPName(name) {
                        return balancedBodyRange(in: scalars, openParen: index, end: scalars.count)
                    }
                    guard let body = balancedBodyRange(in: scalars, openParen: index, end: scalars.count) else {
                        return nil
                    }
                    index = body.upperBound + 1
                }
            } else {
                index += 1
            }
        }
        return nil
    }

    private static func balancedBodyRange(in scalars: [UnicodeScalar], openParen: Int, end: Int) -> Range<Int>? {
        var depth = 0
        var index = openParen
        while index < end {
            if scalars[index] == "(" {
                depth += 1
            } else if scalars[index] == ")" {
                depth -= 1
                if depth == 0 {
                    return (openParen + 1)..<index
                }
            }
            index += 1
        }
        return nil
    }

    private static func parseValueList(in scalars: [UnicodeScalar], range: Range<Int>) -> [Int]? {
        var values: [Int] = []
        var index = range.lowerBound
        while index < range.upperBound {
            skipWhitespace(in: scalars, range: index..<range.upperBound, index: &index)
            guard index < range.upperBound else { break }
            if scalars[index] == "(" || scalars[index] == ")" {
                return nil
            }
            let start = index
            while index < range.upperBound
                && !scalars[index].properties.isWhitespace
                && scalars[index] != "("
                && scalars[index] != ")" {
                index += 1
            }
            if let byte = parseHexByte(scalars[start..<index]), !values.contains(byte) {
                values.append(byte)
            }
        }
        return values
    }

    private static func merge(code: Int, values: [Int], into result: inout [Int: [Int]]) {
        var existing = result[code] ?? []
        for value in values where !existing.contains(value) {
            existing.append(value)
        }
        result[code] = existing
    }

    private static func skipWhitespace(in scalars: [UnicodeScalar], range: Range<Int>, index: inout Int) {
        while index < range.upperBound && scalars[index].properties.isWhitespace {
            index += 1
        }
    }

    private static func isIdentifierScalar(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x30...0x39, 0x41...0x5A, 0x5F, 0x61...0x7A:
            return true
        default:
            return false
        }
    }

    private static func isVCPName(_ scalars: ArraySlice<UnicodeScalar>) -> Bool {
        guard scalars.count == 3 else { return false }
        let i = scalars.startIndex
        return (scalars[i].value | 0x20) == 0x76          // v/V
            && (scalars[i + 1].value | 0x20) == 0x63      // c/C
            && (scalars[i + 2].value | 0x20) == 0x70      // p/P
    }

    private static func parseHexByte(_ scalars: ArraySlice<UnicodeScalar>) -> Int? {
        guard scalars.count == 2 else { return nil }
        let i = scalars.startIndex
        guard let high = hexDigit(scalars[i]), let low = hexDigit(scalars[i + 1]) else {
            return nil
        }
        return (high << 4) | low
    }

    private static func hexDigit(_ scalar: UnicodeScalar) -> Int? {
        switch scalar.value {
        case 0x30...0x39: return Int(scalar.value - 0x30)
        case 0x41...0x46: return Int(scalar.value - 0x41 + 10)
        case 0x61...0x66: return Int(scalar.value - 0x61 + 10)
        default: return nil
        }
    }
}
