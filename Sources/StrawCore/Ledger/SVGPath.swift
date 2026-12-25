import Foundation

/// The subset of SVG path data Font Awesome uses, flattened to moves, lines, cubics and closes.
public enum SVGPath {
    public struct Point: Equatable {
        public var x: Double
        public var y: Double
    }

    public enum Segment: Equatable {
        case move(Point)
        case line(Point)
        case curve(Point, Point, Point)
        case close
    }

    public static func parse(_ text: String) -> [Segment]? {
        var scanner = Reader(bytes: Array(text.utf8))
        var out: [Segment] = []
        var current = Point(x: 0, y: 0), start = current
        var lastCubic: Point?, lastQuad: Point?
        var command: UInt8 = 0

        while scanner.skip() {
            if let letter = scanner.letter() { command = letter }
            else if command == 0 || command | 0x20 == UInt8(ascii: "z") { return nil }
            let relative = command >= UInt8(ascii: "a")
            func point() -> Point? {
                guard let x = scanner.number(), let y = scanner.number() else { return nil }
                return relative ? Point(x: current.x + x, y: current.y + y) : Point(x: x, y: y)
            }
            var cubic: Point?, quad: Point?
            switch Character(UnicodeScalar(command | 0x20)) {
            case "m":
                guard let p = point() else { return nil }
                out.append(.move(p)); current = p; start = p
                // Further pairs after a move are lines.
                command = relative ? UInt8(ascii: "l") : UInt8(ascii: "L")
            case "l":
                guard let p = point() else { return nil }
                out.append(.line(p)); current = p
            case "h":
                guard let x = scanner.number() else { return nil }
                current.x = relative ? current.x + x : x
                out.append(.line(current))
            case "v":
                guard let y = scanner.number() else { return nil }
                current.y = relative ? current.y + y : y
                out.append(.line(current))
            case "c":
                guard let a = point(), let b = point(), let p = point() else { return nil }
                out.append(.curve(a, b, p)); cubic = b; current = p
            case "s":
                let a = lastCubic.map { Point(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                guard let b = point(), let p = point() else { return nil }
                out.append(.curve(a, b, p)); cubic = b; current = p
            case "q", "t":
                let control: Point
                if command | 0x20 == UInt8(ascii: "q") {
                    guard let q = point() else { return nil }
                    control = q
                } else {
                    control = lastQuad.map { Point(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                }
                guard let p = point() else { return nil }
                out.append(.curve(
                    Point(x: current.x + 2.0 / 3 * (control.x - current.x), y: current.y + 2.0 / 3 * (control.y - current.y)),
                    Point(x: p.x + 2.0 / 3 * (control.x - p.x), y: p.y + 2.0 / 3 * (control.y - p.y)), p))
                quad = control; current = p
            case "a":
                guard let rx = scanner.number(), let ry = scanner.number(), let turn = scanner.number(),
                      let large = scanner.flag(), let sweep = scanner.flag(), let p = point() else { return nil }
                out += arc(from: current, to: p, rx: abs(rx), ry: abs(ry), degrees: turn, large: large, sweep: sweep)
                current = p
            case "z":
                out.append(.close); current = start
            default:
                return nil
            }
            lastCubic = cubic
            lastQuad = quad
        }
        return out
    }

    /// Endpoint-to-centre arc conversion from the SVG specification, appendix B.2.4.
    private static func arc(from a: Point, to b: Point, rx: Double, ry: Double, degrees: Double,
                            large: Bool, sweep: Bool) -> [Segment] {
        if a == b { return [] }
        if rx == 0 || ry == 0 { return [.line(b)] }
        let phi = degrees * .pi / 180, cosPhi = cos(phi), sinPhi = sin(phi)
        let dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2
        let x = cosPhi * dx + sinPhi * dy, y = -sinPhi * dx + cosPhi * dy
        var rx = rx, ry = ry
        let scale = x * x / (rx * rx) + y * y / (ry * ry)
        if scale > 1 { rx *= scale.squareRoot(); ry *= scale.squareRoot() }
        let top = rx * rx * ry * ry - rx * rx * y * y - ry * ry * x * x
        let bottom = rx * rx * y * y + ry * ry * x * x
        let k = (large == sweep ? -1 : 1) * max(0, top / bottom).squareRoot()
        let cx = k * rx * y / ry, cy = -k * ry * x / rx
        let centre = Point(x: cosPhi * cx - sinPhi * cy + (a.x + b.x) / 2,
                           y: sinPhi * cx + cosPhi * cy + (a.y + b.y) / 2)
        let begin = atan2((y - cy) / ry, (x - cx) / rx)
        var span = atan2((-y - cy) / ry, (-x - cx) / rx) - begin
        if sweep && span < 0 { span += 2 * .pi }
        if !sweep && span > 0 { span -= 2 * .pi }
        let count = max(1, Int((abs(span) / (.pi / 2)).rounded(.up)))
        let step = span / Double(count), handle = 4.0 / 3 * tan(step / 4)
        func place(_ u: Double, _ v: Double) -> Point {
            Point(x: centre.x + rx * u * cosPhi - ry * v * sinPhi, y: centre.y + rx * u * sinPhi + ry * v * cosPhi)
        }
        return (0..<count).map { i in
            let t1 = begin + Double(i) * step, t2 = t1 + step
            return .curve(place(cos(t1) - handle * sin(t1), sin(t1) + handle * cos(t1)),
                          place(cos(t2) + handle * sin(t2), sin(t2) - handle * cos(t2)),
                          i == count - 1 ? b : place(cos(t2), sin(t2)))
        }
    }

    private struct Reader {
        let bytes: [UInt8]
        var i = 0

        mutating func skip() -> Bool {
            while i < bytes.count && (bytes[i] == 32 || bytes[i] == 44 || bytes[i] == 10) { i += 1 }
            return i < bytes.count
        }

        mutating func letter() -> UInt8? {
            guard skip() else { return nil }
            let c = bytes[i] | 0x20
            guard c >= UInt8(ascii: "a") && c <= UInt8(ascii: "z") && c != UInt8(ascii: "e") else { return nil }
            defer { i += 1 }
            return bytes[i]
        }

        /// Arc flags are a single digit and may be written without separators.
        mutating func flag() -> Bool? {
            guard skip(), bytes[i] == 48 || bytes[i] == 49 else { return nil }
            defer { i += 1 }
            return bytes[i] == 49
        }

        mutating func number() -> Double? {
            guard skip() else { return nil }
            let begin = i
            var seenDot = false, seenExponent = false
            if bytes[i] == 43 || bytes[i] == 45 { i += 1 }
            while i < bytes.count {
                let c = bytes[i]
                if c >= 48 && c <= 57 { i += 1 }
                else if c == 46 && !seenDot && !seenExponent { seenDot = true; i += 1 }
                else if (c == 101 || c == 69) && !seenExponent {
                    seenExponent = true
                    i += 1
                    if i < bytes.count && (bytes[i] == 43 || bytes[i] == 45) { i += 1 }
                } else { break }
            }
            return Double(String(decoding: bytes[begin..<i], as: UTF8.self))
        }
    }
}
