/// A formula as a tree, ready to be laid out.
public indirect enum MathNode: Equatable, Sendable {
    case symbol(String, MathClass)
    /// Ordinary words, or the name of a function.
    case text(String, TextStyle, MathClass)
    case row([MathNode])
    /// A fraction, or without a line two things on top of each other, as in a binomial.
    case fraction(MathNode, MathNode, hasLine: Bool, MathStyle?)
    case root(MathNode, degree: MathNode?)
    /// `limits` is nil when TeX decides whether they go above and below.
    case scripts(MathNode, sub: MathNode?, sup: MathNode?, limits: Bool?)
    case accent(MathNode, String, isWide: Bool)
    /// Something that grows as wide as the content, above or below it: a line, a brace or an arrow.
    case stretched(MathNode, String, isAbove: Bool)
    /// An arrow that is as long as the label above it.
    case arrow(String, label: MathNode)
    case fenced(String, [MathNode], [String])
    case delimiter(String, scale: Double, MathClass)
    case table([[MathNode]], TableKind)
    case space(Double)
    case styled(MathStyle, MathNode)
    case boxed(MathNode)

    public enum TextStyle: Equatable, Sendable { case upright, bold, italic, monospaced }
    public enum MathStyle: Int, Equatable, Sendable { case display, text, script, scriptOfScript }
    public enum TableKind: Equatable, Sendable {
        /// One letter for each column: l, c or r, and | for a line. Empty when all are centred.
        case matrix(String), small, cases, aligned, centred
    }
}

/// Reads the part of LaTeX that formulas in answers use. It throws for anything else, because leaving out
/// a command it does not know could change what the formula means.
public struct MathParser {
    private struct Failure: Error {}

    private static let maximumLength = 4000
    /// Much deeper than real formulas, and shallow enough for the stack.
    private static let maximumDepth = 40

    private let characters: [Character]
    private var index = 0
    private var depth = 0
    private var alphabet = MathAlphabet.normal

    /// The formula, or nil if it is not one that can be drawn.
    public static func parse(_ latex: String) -> MathNode? {
        guard latex.utf8.count <= maximumLength else { return nil }
        var parser = MathParser(characters: Array(latex))
        // Several lines without an environment are allowed in answers, though not in LaTeX.
        guard let rows = try? parser.rows(), parser.index == parser.characters.count else { return nil }
        if rows.count == 1, rows[0].count == 1 { return rows[0][0] == .row([]) ? nil : rows[0][0] }
        return rows.contains { $0.count > 1 } ? .table(rows, .aligned) : .table(rows, .centred)
    }

    private init(characters: [Character]) { self.characters = characters }

    // MARK: Reading

    private var next: Character? { index < characters.count ? characters[index] : nil }

    private mutating func skipSpaces() {
        while next?.isWhitespace == true { index += 1 }
    }

    private mutating func skip(_ text: String) -> Bool {
        guard characters[index...].starts(with: text) else { return false }
        // \left must not match the start of \leftarrow.
        if text.count > 2, text.first == "\\", index + text.count < characters.count, characters[index + text.count].isASCIILetter {
            return false
        }
        index += text.count
        return true
    }

    /// The name of a command, after its backslash.
    private mutating func command() throws -> String {
        guard let first = next else { throw Failure() }
        index += 1
        guard first.isASCIILetter else { return first.isWhitespace ? " " : String(first) }
        var name = String(first)
        while let character = next, character.isASCIILetter {
            name.append(character)
            index += 1
        }
        if next == "*" , name == "operatorname" {
            index += 1
            name += "*"
        }
        return name
    }

    /// The characters between braces, unread.
    private mutating func rawArgument() throws -> String {
        skipSpaces()
        guard skip("{") else { throw Failure() }
        var text = "", level = 1
        while let character = next {
            index += 1
            if character == "\\", let escaped = next, "{}$%&#_ ".contains(escaped) {
                text.append(escaped)
                index += 1
                continue
            }
            if character == "{" { level += 1 }
            if character == "}" { level -= 1 }
            if level == 0 { return text }
            if character != "{", character != "}" { text.append(character) }
        }
        throw Failure()
    }

    /// One group in braces, or one symbol.
    private mutating func argument() throws -> MathNode {
        skipSpaces()
        if skip("{") {
            let content = try row()
            guard skip("}") else { throw Failure() }
            return content
        }
        guard let node = try atom() else { throw Failure() }
        return node
    }

    private mutating func delimiter() throws -> String {
        skipSpaces()
        guard let first = next else { throw Failure() }
        index += 1
        let name = first == "\\" ? "\\" + (try command()) : String(first)
        guard let delimiter = MathSymbols.delimiters[name] else { throw Failure() }
        return delimiter
    }

    // MARK: Structure

    private mutating func rows() throws -> [[MathNode]] {
        var rows: [[MathNode]] = [[]]
        while true {
            rows[rows.count - 1].append(try row())
            if skip("&") { continue }
            guard skip("\\\\") else { break }
            skipSpaces()
            // Extra space after a line, such as \\[4pt], is not worth the trouble.
            if next == "[", let end = characters[index...].firstIndex(of: "]"),
               characters[(index + 1)..<end].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".- ".contains($0)) }) {
                index = end + 1
            }
            rows.append([])
        }
        // The last line often ends with \\ too.
        if rows.count > 1, rows.last! == [.row([])] { rows.removeLast() }
        return rows
    }

    /// Everything up to the end of a group, a cell or the formula.
    private mutating func row() throws -> MathNode {
        depth += 1
        defer { depth -= 1 }
        guard depth <= Self.maximumDepth else { throw Failure() }
        let outerAlphabet = alphabet
        defer { alphabet = outerAlphabet }

        var nodes: [MathNode] = []
        while true {
            skipSpaces()
            guard let character = next, character != "}", character != "&" else { break }
            if character == "\\" {
                let start = index
                index += 1
                let name = try command()
                if ["\\", "right", "middle", "end"].contains(name) {
                    index = start
                    break
                }
                if let style = Self.styles[name] {
                    nodes.append(.styled(style, try row()))
                    break
                }
                index = start
            }
            guard let atom = try atom() else { continue }
            nodes.append(try scripts(on: atom))
        }
        return nodes.count == 1 ? nodes[0] : .row(nodes)
    }

    private static let styles: [String: MathNode.MathStyle] = [
        "displaystyle": .display, "textstyle": .text, "scriptstyle": .script, "scriptscriptstyle": .scriptOfScript,
    ]

    private mutating func scripts(on base: MathNode) throws -> MathNode {
        var sub: MathNode?, sup: MathNode?, limits: Bool?
        while true {
            skipSpaces()
            if skip("\\limits") {
                limits = true
            } else if skip("\\nolimits") {
                limits = false
            } else if next == "'" || next == "’" {
                var primes = ""
                while next == "'" || next == "’" {
                    primes += "′"
                    index += 1
                }
                guard sup == nil else { throw Failure() }
                sup = .symbol(primes, .ordinary)
                // f'^2 has both.
                if skip("^") { sup = .row([sup!, try argument()]) }
            } else if next == "^", sup == nil {
                index += 1
                sup = try argument()
            } else if next == "_", sub == nil {
                index += 1
                sub = try argument()
            } else {
                break
            }
        }
        if next == "^" || next == "_" { throw Failure() }
        return sub == nil && sup == nil ? base : .scripts(base, sub: sub, sup: sup, limits: limits)
    }

    /// One symbol or command, or nil for something that takes no room.
    private mutating func atom() throws -> MathNode? {
        depth += 1
        defer { depth -= 1 }
        guard depth <= Self.maximumDepth, let character = next else { throw Failure() }
        index += 1
        switch character {
        case "{":
            let content = try row()
            guard skip("}") else { throw Failure() }
            // In braces, a symbol such as = has no space around it.
            return .row([content])
        case "\\": return try command(named: command())
        case "}", "&", "#", "$", "%": throw Failure()
        // Scripts without a base, as in {}^{14}C.
        case "^", "_":
            index -= 1
            return .row([])
        case "'", "’":
            index -= 1
            return .row([])
        case "~": return .space(0.25)
        case "-": return .symbol("−", .binary)
        case "*": return .symbol("∗", .binary)
        default:
            let text = String(character)
            return .symbol(alphabet.apply(to: text), MathSymbols.classes[text] ?? .ordinary)
        }
    }

    private mutating func command(named name: String) throws -> MathNode? {
        if let symbol = MathSymbols.commands[name] { return .symbol(alphabet.apply(to: symbol.character), symbol.kind) }
        if let width = MathSymbols.spaces[name] { return .space(width) }
        if MathSymbols.functions.contains(name) { return .text(name, .upright, .op) }
        if let function = MathSymbols.functionsWithLimits[name] {
            return .scripts(.text(function, .upright, .op), sub: nil, sup: nil, limits: nil)
        }
        if let accent = MathSymbols.accents[name] { return .accent(try argument(), accent, isWide: name.hasPrefix("wide")) }
        if let scale = Self.sizes[name.trimmingSuffix(in: "lrm")] {
            let kind: MathClass = name.hasSuffix("l") ? .open : name.hasSuffix("r") ? .close : name.hasSuffix("m") ? .relation : .ordinary
            return .delimiter(try delimiter(), scale: scale, kind)
        }
        if let alphabet = MathAlphabet(command: name) {
            let outer = self.alphabet
            self.alphabet = alphabet
            defer { self.alphabet = outer }
            return try argument()
        }

        switch name {
        case "frac", "cfrac", "dfrac", "tfrac":
            let style: MathNode.MathStyle? = name == "frac" ? nil : name == "tfrac" ? .text : .display
            return .fraction(try argument(), try argument(), hasLine: true, style)
        case "binom", "dbinom", "tbinom":
            let style: MathNode.MathStyle? = name == "binom" ? nil : name == "tbinom" ? .text : .display
            return .fenced("(", [.fraction(try argument(), try argument(), hasLine: false, style)], [")"])
        case "sqrt":
            skipSpaces()
            var degree: MathNode?
            if next == "[" {
                guard let end = characters[index...].firstIndex(of: "]") else { throw Failure() }
                degree = Self.parse(String(characters[(index + 1)..<end]))
                guard degree != nil else { throw Failure() }
                index = end + 1
            }
            return .root(try argument(), degree: degree)
        case "text", "textrm", "textnormal", "mbox", "textsf": return .text(try words(), .upright, .ordinary)
        case "textbf": return .text(try words(), .bold, .ordinary)
        case "textit", "emph": return .text(try words(), .italic, .ordinary)
        case "texttt": return .text(try words(), .monospaced, .ordinary)
        case "operatorname": return .text(try words(), .upright, .op)
        case "operatorname*": return .scripts(.text(try words(), .upright, .op), sub: nil, sup: nil, limits: nil)
        case "overline": return .stretched(try argument(), "‾", isAbove: true)
        case "underline": return .stretched(try argument(), "_", isAbove: false)
        case "overbrace": return .scripts(.stretched(try argument(), "⏞", isAbove: true), sub: nil, sup: nil, limits: true)
        case "underbrace": return .scripts(.stretched(try argument(), "⏟", isAbove: false), sub: nil, sup: nil, limits: true)
        case "overrightarrow": return .stretched(try argument(), "→", isAbove: true)
        case "overleftarrow": return .stretched(try argument(), "←", isAbove: true)
        case "overset", "stackrel":
            let above = try argument()
            return .scripts(try argument(), sub: nil, sup: above, limits: true)
        case "underset":
            let below = try argument()
            return .scripts(try argument(), sub: below, sup: nil, limits: true)
        case "xrightarrow", "xleftarrow":
            skipSpaces()
            // A second label, below the arrow.
            guard next != "[" else { throw Failure() }
            return .arrow(name == "xrightarrow" ? "→" : "←", label: try argument())
        case "boxed", "fbox": return .boxed(name == "boxed" ? try argument() : .text(try words(), .upright, .ordinary))
        case "not":
            guard case .symbol(let symbol, let kind)? = try atom() else { throw Failure() }
            return .symbol(symbol + "\u{338}", kind)
        case "bmod": return .text("mod", .upright, .binary)
        case "pmod":
            return .row([.space(1), .symbol("(", .open), .text("mod", .upright, .ordinary), .space(1 / 3), try argument(), .symbol(")", .close)])
        case "tag": return .row([.space(2), .text("(" + (try words()) + ")", .upright, .ordinary)])
        case "label":
            _ = try rawArgument()
            return nil
        case "nonumber", "notag": return nil
        // The formula has the colour of the text, which is readable in light and dark.
        case "textcolor", "color":
            _ = try rawArgument()
            return name == "color" ? nil : try argument()
        case "left": return try fenced()
        case "begin": return try environment(rawArgument())
        default: throw Failure()
        }
    }

    private static let sizes: [String: Double] = ["big": 1.2, "Big": 1.8, "bigg": 2.4, "Bigg": 3]

    private mutating func words() throws -> String {
        let text = try rawArgument()
        // Commands and formulas inside words are rare.
        guard !text.contains("\\"), !text.contains("$") else { throw Failure() }
        return text
    }

    private mutating func fenced() throws -> MathNode {
        let left = try delimiter()
        var parts = [try row()], delimiters: [String] = []
        while skip("\\middle") {
            delimiters.append(try delimiter())
            parts.append(try row())
        }
        guard skip("\\right") else { throw Failure() }
        return .fenced(left, parts, delimiters + [try delimiter()])
    }

    private mutating func environment(_ name: String) throws -> MathNode {
        var columns = ""
        if name == "array" { columns = try rawArgument().filter { !$0.isWhitespace } }
        guard columns.allSatisfy("lcr|".contains) else { throw Failure() }
        let cells = try rows()
        guard skip("\\end"), try rawArgument() == name else { throw Failure() }

        switch name {
        case "matrix", "array": return .table(cells, .matrix(columns))
        case "smallmatrix": return .table(cells, .small)
        case "pmatrix": return .fenced("(", [.table(cells, .matrix(""))], [")"])
        case "bmatrix": return .fenced("[", [.table(cells, .matrix(""))], ["]"])
        case "Bmatrix": return .fenced("{", [.table(cells, .matrix(""))], ["}"])
        case "vmatrix": return .fenced("|", [.table(cells, .matrix(""))], ["|"])
        case "Vmatrix": return .fenced("‖", [.table(cells, .matrix(""))], ["‖"])
        case "cases": return .fenced("{", [.table(cells, .cases)], [""])
        case "aligned", "align", "align*", "split", "eqnarray", "eqnarray*": return .table(cells, .aligned)
        case "gathered", "gather", "gather*", "equation", "equation*": return .table(cells, .centred)
        default: throw Failure()
        }
    }
}

private extension Character {
    var isASCIILetter: Bool { isASCII && isLetter }
}

private extension String {
    /// \bigl, \bigr and \bigm are \big with a class.
    func trimmingSuffix(in letters: String) -> String {
        guard hasPrefix("big") || hasPrefix("Big"), let last, letters.contains(last) else { return self }
        return String(dropLast())
    }
}

/// Unicode has its own letters for each style of mathematics.
enum MathAlphabet {
    case normal, upright, bold, boldItalic, blackboard, script, fraktur, sans, monospaced

    init?(command: String) {
        switch command {
        case "mathrm", "mathup", "rm": self = .upright
        case "mathit", "mathnormal": self = .normal
        case "mathbf": self = .bold
        case "boldsymbol", "bm": self = .boldItalic
        case "mathbb": self = .blackboard
        case "mathcal", "mathscr": self = .script
        case "mathfrak": self = .fraktur
        case "mathsf": self = .sans
        case "mathtt": self = .monospaced
        default: return nil
        }
    }

    /// Where A, a, 0, Α and α start. Unicode placed some letters elsewhere, long before it had the rest.
    private var starts: (upper: UInt32, lower: UInt32, digit: UInt32?, greekUpper: UInt32?, greekLower: UInt32?)? {
        switch self {
        case .normal: (0x1D434, 0x1D44E, nil, nil, 0x1D6FC)
        case .upright: nil
        case .bold: (0x1D400, 0x1D41A, 0x1D7CE, 0x1D6A8, 0x1D6C2)
        case .boldItalic: (0x1D468, 0x1D482, 0x1D7CE, 0x1D71C, 0x1D736)
        case .blackboard: (0x1D538, 0x1D552, 0x1D7D8, nil, nil)
        case .script: (0x1D49C, 0x1D4B6, nil, nil, nil)
        case .fraktur: (0x1D504, 0x1D51E, nil, nil, nil)
        case .sans: (0x1D5A0, 0x1D5BA, 0x1D7E2, nil, nil)
        case .monospaced: (0x1D670, 0x1D68A, 0x1D7F6, nil, nil)
        }
    }

    private static let exceptions: [UInt32: UInt32] = [
        0x1D455: 0x210E, 0x1D53A: 0x2102, 0x1D53F: 0x210D, 0x1D545: 0x2115, 0x1D547: 0x2119, 0x1D548: 0x211A, 0x1D549: 0x211D,
        0x1D551: 0x2124, 0x1D49D: 0x212C, 0x1D4A0: 0x2130, 0x1D4A1: 0x2131, 0x1D4A3: 0x210B, 0x1D4A4: 0x2110, 0x1D4A7: 0x2112,
        0x1D4A8: 0x2133, 0x1D4AD: 0x211B, 0x1D4BA: 0x212F, 0x1D4BC: 0x210A, 0x1D4C4: 0x2134, 0x1D506: 0x212D, 0x1D50B: 0x210C,
        0x1D50C: 0x2111, 0x1D515: 0x211C, 0x1D51D: 0x2128,
    ]
    /// These follow omega in Unicode's mathematical letters.
    private static let greekVariants: [UInt32: UInt32] = [0x2202: 25, 0x3F5: 26, 0x3D1: 27, 0x3F0: 28, 0x3D5: 29, 0x3F1: 30, 0x3D6: 31]

    func apply(to text: String) -> String {
        guard let starts, let scalar = text.unicodeScalars.first, text.unicodeScalars.count == 1 else { return text }
        let value = scalar.value
        let styled: UInt32? = switch value {
        case 0x41...0x5A: starts.upper + value - 0x41
        case 0x61...0x7A: starts.lower + value - 0x61
        case 0x30...0x39: starts.digit.map { $0 + value - 0x30 }
        case 0x391...0x3A9: starts.greekUpper.map { $0 + value - 0x391 }
        case 0x3B1...0x3C9: starts.greekLower.map { $0 + value - 0x3B1 }
        default: Self.greekVariants[value].flatMap { offset in starts.greekLower.map { $0 + offset } }
        }
        return styled.flatMap { Unicode.Scalar(Self.exceptions[$0] ?? $0) }.map { String($0) } ?? text
    }
}
