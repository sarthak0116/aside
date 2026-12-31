import Foundation

/// An answer that needs no question: the result of a sum, or a chat in which the user asked the same before. Everything
/// happens on this Mac. A wrong whisper is worse than none, so it is silent when in doubt.
public enum Whisper: Equatable {
    /// Without separators, as the user would type it.
    case number(String)
    case asked(AskedQuestion)

    private static let longest = 100

    /// The result if the whole text is a sum. Not for `24/7`, dates and phone numbers, which look like one.
    public static func sum(_ text: String, decimalSeparator: String = Locale.current.decimalSeparator ?? ".") -> String? {
        var text = text.trimmingCharacters(in: .whitespaces)
        while let last = text.last, "=? ".contains(last) { text.removeLast() }
        guard !text.isEmpty, text.count <= longest else { return nil }
        for (from, to) in [("×", "*"), ("÷", "/"), ("−", "-")] { text = text.replacing(from, with: to) }
        guard let plain = withoutSeparators(text, decimal: decimalSeparator) else { return nil }
        if let match = plain.wholeMatch(of: #/(\d+(?:\.\d+)?) ?% of (\d+(?:\.\d+)?)/#.ignoresCase()), let share = Double(match.1), let whole = Double(match.2) {
            return written(share * whole / 100)
        }
        guard plain.allSatisfy({ "0123456789.+-*/^() ".contains($0) }), plain.firstMatch(of: #/[\d.] +[\d.]/#) == nil else { return nil }
        // Between two values. A minus in front of a number is not a sum yet.
        let isClear = plain.firstMatch(of: #/[\d)] ?[+*^] ?[\d(.-]/#) != nil || plain.firstMatch(of: #/[\d)] [\/-] [\d(.-]/#) != nil
        guard isClear else { return nil }
        return Calculator(plain, [:]).result.flatMap(written)
    }

    /// With a point before the decimals and nothing between the thousands. Nil if that is not clear.
    private static func withoutSeparators(_ text: String, decimal: String) -> String? {
        let group = decimal == "," ? "." : ","
        let groups = group == "," ? #/(\d),(?=\d{3}(?!\d))/# : #/(\d)\.(?=\d{3}(?!\d))/#
        let plain = text.replacing(groups) { String($0.output.1) }
        return plain.contains(group) ? nil : plain.replacing(decimal, with: ".")
    }

    private static func written(_ number: Double) -> String? {
        guard number.isFinite, abs(number) < 1e15 else { return nil }
        let style = FloatingPointFormatStyle<Double>(locale: Locale(identifier: "en_US_POSIX")).grouping(.never).precision(.significantDigits(1...10))
        return abs(number) >= 1e10 ? number.formatted(style.precision(.fractionLength(0...2))) : number.formatted(style)
    }
}

/// A question in a saved chat.
public struct AskedQuestion: Equatable {
    public let chatID: UUID
    public let text: String
    public let date: Date

    public init(chatID: UUID, text: String, date: Date) { (self.chatID, self.text, self.date) = (chatID, text, date) }
}

/// Finds a question that the user has asked before in other words.
public struct QuestionMemory {
    private let questions: [(question: AskedQuestion, words: Set<String>)]
    /// Rare words say more than common ones.
    private let weights: [String: Double]

    public init(_ questions: [AskedQuestion]) {
        self.questions = questions.sorted { $0.date > $1.date }.compactMap { question in
            let words = Self.words(of: question.text)
            return words.isEmpty ? nil : (question, words)
        }
        let counts = self.questions.reduce(into: [String: Int]()) { counts, one in one.words.forEach { counts[$0, default: 0] += 1 } }
        let total = Double(self.questions.count)
        weights = counts.mapValues { log(1 + total / Double($0)) }
    }

    /// The newest of the questions that fit best. Nil without a strong match.
    public func match(_ draft: String) -> AskedQuestion? {
        let words = Self.words(of: draft)
        guard !words.isEmpty else { return nil }
        // A word that is in no question is as rare as can be.
        let unknown = log(1 + Double(questions.count))
        func weight(_ words: Set<String>) -> Double { words.reduce(0) { $0 + (weights[$1] ?? unknown) } }
        let numbers = words.filter { $0.contains(where: \.isNumber) }, whole = weight(words)
        var best: (question: AskedQuestion, score: Double)?
        for (question, asked) in questions {
            let shared = words.intersection(asked)
            // One word is enough only if it is all there is. Another number is another question.
            guard shared.count > 1 || shared.count == words.count && shared.count == asked.count,
                  asked.filter({ $0.contains(where: \.isNumber) }) == numbers else { continue }
            let common = weight(shared), ofDraft = common / whole, ofAsked = common / weight(asked)
            guard ofDraft >= 0.8, ofAsked >= 0.5, ofDraft + ofAsked > best?.score ?? 0 else { continue }
            best = (question, ofDraft + ofAsked)
        }
        return best?.question
    }

    /// The words that carry the meaning, without their endings. None if the answer changes from day to day.
    private static func words(of text: String) -> Set<String> {
        let all = text.prefix(500).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacing(#/[’']\w+/#, with: "")
            .split { !$0.isLetter && !$0.isNumber && $0 != "_" }.map(String.init)
        guard all.allSatisfy({ !changing.contains($0) }) else { return [] }
        return Set(all.filter { !common.contains($0) }.map(stem))
    }

    private static func stem(_ word: String) -> String {
        for ending in ["ing", "ely", "ly", "ed", "es", "s", "e"] where word.hasSuffix(ending) && word.count - ending.count >= 3 {
            return String(word.dropLast(ending.count))
        }
        return word
    }

    private static let common = Set("""
        a about an and any are as at be been by can could did do does explain for from get give had has have how i if in into is it its let me \
        my of on onto or our please shall should show so some tell than that the their them then there these they this those to up us use using \
        want was we were what when where which who why will with would write you your
        """.split(separator: " ").map(String.init))

    private static let changing: Set<String> = [
        "today", "tonight", "tomorrow", "yesterday", "now", "currently", "current", "latest", "weather", "news", "price", "score",
    ]
}
