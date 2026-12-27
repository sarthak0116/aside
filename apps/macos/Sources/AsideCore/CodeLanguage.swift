/// What a programming language looks like, as far as colours need it.
struct CodeLanguage {
    struct Quote {
        let mark: String
        var spansLines = false
    }

    var keywords: Set<String> = []
    var lineComments: [String] = []
    var blockComment: (start: String, end: String)?
    /// Longer marks come first, because `"""` also starts with `"`.
    var quotes = [Quote(mark: "\""), Quote(mark: "'")]
    /// Names that start with a capital letter are types.
    var hasTypes = false
    var ignoresCase = false
    var isMarkup = false
    var isCSS = false
    /// Lines such as `#include`.
    var hasDirectives = false
    /// Strings such as `f'text'`.
    var hasQuotePrefixes = false

    /// Finds the language of a code block, such as "swift" or "js title=app.js". Returns nil if it is unknown.
    static func named(_ info: String) -> CodeLanguage? {
        guard let name = info.split(whereSeparator: { $0.isWhitespace || $0 == "{" || $0 == "," }).first?.lowercased() else { return nil }
        return all[aliases[name] ?? name]
    }

    private static let aliases = [
        "js": "javascript", "jsx": "javascript", "mjs": "javascript", "cjs": "javascript", "node": "javascript",
        "ts": "typescript", "tsx": "typescript", "py": "python", "python3": "python", "rb": "ruby",
        "bash": "sh", "zsh": "sh", "shell": "sh", "console": "sh", "fish": "sh", "terminal": "sh",
        "yml": "yaml", "ini": "toml", "conf": "toml", "docker": "dockerfile",
        "h": "c", "c++": "cpp", "cc": "cpp", "hpp": "cpp", "objc": "c", "objective-c": "c", "objectivec": "c",
        "cs": "csharp", "c#": "csharp", "kt": "kotlin", "rs": "rust", "golang": "go",
        "htm": "html", "xml": "html", "svg": "html", "vue": "html", "plist": "html",
        "scss": "css", "sass": "css", "less": "css", "jsonc": "json", "json5": "json",
        "postgresql": "sql", "postgres": "sql", "mysql": "sql", "sqlite": "sql",
    ]

    private static func words(_ text: String) -> Set<String> { Set(text.split(separator: " ").map(String.init)) }

    /// Languages with // and /* */ comments.
    private static func curly(_ keywords: String, quotes: [Quote] = [Quote(mark: "\""), Quote(mark: "'")]) -> CodeLanguage {
        CodeLanguage(
            keywords: words(keywords), lineComments: ["//"], blockComment: ("/*", "*/"), quotes: quotes, hasTypes: true
        )
    }

    private static let all: [String: CodeLanguage] = {
        let script = """
        async await break case catch class const continue debugger default delete do else export extends false finally for \
        from function get if import in instanceof let new null of return set static super switch this throw true try typeof \
        undefined var void while with yield
        """
        let scriptQuotes = [Quote(mark: "\""), Quote(mark: "'"), Quote(mark: "`", spansLines: true)]
        let c = """
        auto bool break case char const continue default do double else enum extern false float for goto if inline int long \
        nullptr register return short signed sizeof static struct switch true typedef union unsigned void volatile while NULL
        """
        var languages = [
            "swift": curly("""
                actor any as associatedtype async await break case catch class continue default defer deinit do else enum \
                extension fallthrough false fileprivate final for func get guard if import in indirect init inout internal is \
                lazy let mutating nil nonisolated open operator override private protocol public repeat required rethrows \
                return self Self set some static struct subscript super switch throw throws true try typealias var weak where while
                """, quotes: [Quote(mark: "\"\"\"", spansLines: true), Quote(mark: "\"")]),
            "javascript": curly(script, quotes: scriptQuotes),
            "typescript": curly(script + """
                 abstract any as asserts boolean declare enum implements interface keyof namespace never number private \
                protected public readonly satisfies string type unknown
                """, quotes: scriptQuotes),
            "java": curly("""
                abstract assert boolean break byte case catch char class continue default do double else enum extends false \
                final finally float for if implements import instanceof int interface long native new null package private \
                protected public record return sealed short static super switch synchronized this throw throws true try var \
                void volatile while
                """, quotes: [Quote(mark: "\"\"\"", spansLines: true), Quote(mark: "\""), Quote(mark: "'")]),
            "kotlin": curly("""
                as break by class companion continue data do else enum false for fun if import in interface internal is \
                lateinit null object open override package private protected public return sealed super suspend this throw \
                true try typealias val var when while
                """, quotes: [Quote(mark: "\"\"\"", spansLines: true), Quote(mark: "\""), Quote(mark: "'")]),
            "c": curly(c),
            "cpp": curly(c + """
                 catch class constexpr delete explicit friend mutable namespace new noexcept operator override private \
                protected public template this throw try typename using virtual
                """),
            "csharp": curly("""
                abstract as async await base bool break byte case catch char class const continue decimal default do double \
                else enum event false finally float for foreach get if in int interface internal is lock long namespace new \
                null object out override params private protected public readonly record ref return sealed set static string \
                struct switch this throw true try using var virtual void while yield
                """),
            "go": curly("""
                any bool break byte case chan const continue default defer else error fallthrough false float64 for func go \
                goto if import int int64 interface make map nil package range return rune select string struct switch true \
                type uint var
                """, quotes: scriptQuotes),
            // No single quotes, because 'a is also a lifetime.
            "rust": curly("""
                as async await bool break const continue crate dyn else enum extern false fn for i32 i64 if impl in let loop \
                match mod move mut pub ref return self Self static str struct super trait true type u8 u32 u64 unsafe use \
                usize where while
                """, quotes: [Quote(mark: "\"", spansLines: true)]),
            "dart": curly(script + " abstract bool double dynamic enum final int late mixin num required String"),
            "php": curly("""
                abstract array as break case catch class const continue default do echo else elseif extends false final fn \
                for foreach function if implements interface match namespace new null private protected public readonly \
                require return static switch throw trait true try use while
                """),
            "python": CodeLanguage(
                keywords: words("""
                    and as assert async await break case class continue def del elif else except False finally for from global \
                    if import in is lambda match None nonlocal not or pass raise return self True try while with yield
                    """),
                lineComments: ["#"],
                quotes: [
                    Quote(mark: "\"\"\"", spansLines: true), Quote(mark: "'''", spansLines: true),
                    Quote(mark: "\""), Quote(mark: "'"),
                ],
                hasTypes: true, hasQuotePrefixes: true
            ),
            "ruby": CodeLanguage(
                keywords: words("""
                    alias and begin break case class def do else elsif end ensure false for if in module next nil not or \
                    private raise require rescue return self super then true unless until when while yield
                    """),
                lineComments: ["#"], hasTypes: true
            ),
            "sh": CodeLanguage(
                keywords: words("""
                    case do done elif else esac export fi for function if in local return select set source sudo then until while
                    """),
                lineComments: ["#"], quotes: [Quote(mark: "\"", spansLines: true), Quote(mark: "'", spansLines: true)]
            ),
            "sql": CodeLanguage(
                keywords: words("""
                    add all alter and as asc begin between by case check column commit constraint create cross default delete \
                    desc distinct drop else end exists false foreign from full group having if in index inner insert into is \
                    join key left like limit not null offset on or order outer primary references returning right rollback \
                    select set table then true union unique update using values view when where with
                    """),
                lineComments: ["--"], blockComment: ("/*", "*/"), ignoresCase: true
            ),
            "lua": CodeLanguage(
                keywords: words("""
                    and break do else elseif end false for function goto if in local nil not or repeat return then true until while
                    """),
                lineComments: ["--"]
            ),
            "yaml": CodeLanguage(keywords: ["true", "false", "null"], lineComments: ["#"]),
            "toml": CodeLanguage(keywords: ["true", "false"], lineComments: ["#", ";"]),
            "dockerfile": CodeLanguage(
                keywords: words("ADD ARG AS CMD COPY ENTRYPOINT ENV EXPOSE FROM HEALTHCHECK LABEL RUN SHELL USER VOLUME WORKDIR"),
                lineComments: ["#"]
            ),
            "json": CodeLanguage(keywords: ["true", "false", "null"], lineComments: ["//"], blockComment: ("/*", "*/")),
            "css": CodeLanguage(blockComment: ("/*", "*/"), isCSS: true),
            "html": CodeLanguage(
                blockComment: ("<!--", "-->"),
                quotes: [Quote(mark: "\"", spansLines: true)], isMarkup: true
            ),
        ]
        for name in ["c", "cpp", "csharp"] { languages[name]?.hasDirectives = true }
        return languages
    }()
}
