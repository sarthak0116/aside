/// How TeX spaces a symbol.
public enum MathClass: Sendable {
    case ordinary, op, binary, relation, open, close, punctuation, inner
}

enum MathSymbols {
    /// The symbol and its class for a command such as `\alpha`.
    static let commands: [String: (character: String, kind: MathClass)] = {
        var symbols: [String: (String, MathClass)] = [:]
        for (kind, list) in lists {
            let words = list.split(whereSeparator: \.isWhitespace)
            for index in stride(from: 0, to: words.count - 1, by: 2) {
                symbols[String(words[index])] = (String(words[index + 1]), kind)
            }
        }
        return symbols
    }()

    /// The class of a symbol typed as itself, such as ≤.
    static let classes: [String: MathClass] = {
        var classes: [String: MathClass] = [
            "+": .binary, "−": .binary, "∗": .binary, "=": .relation, "<": .relation, ">": .relation, ":": .relation,
            "(": .open, "[": .open, ")": .close, "]": .close, "!": .close, "?": .close, ",": .punctuation, ";": .punctuation,
        ]
        // Some symbols are in several lists, and the first one is meant when they are typed, as in |x|.
        for (kind, list) in lists {
            for word in list.split(whereSeparator: \.isWhitespace) where word.count == 1 && classes[String(word)] == nil {
                classes[String(word)] = kind
            }
        }
        return classes
    }()

    static let delimiters: [String: String] = [
        "(": "(", ")": ")", "[": "[", "]": "]", "|": "|", "/": "/", "<": "⟨", ">": "⟩", ".": "",
        "\\{": "{", "\\}": "}", "\\|": "‖", "\\lbrace": "{", "\\rbrace": "}", "\\lbrack": "[", "\\rbrack": "]",
        "\\langle": "⟨", "\\rangle": "⟩", "\\lfloor": "⌊", "\\rfloor": "⌋", "\\lceil": "⌈", "\\rceil": "⌉",
        "\\vert": "|", "\\lvert": "|", "\\rvert": "|", "\\Vert": "‖", "\\lVert": "‖", "\\rVert": "‖", "\\backslash": "\\",
        "\\uparrow": "↑", "\\downarrow": "↓", "\\updownarrow": "↕",
    ]

    /// Names that are written upright. The second list has its limits below in a formula on its own line.
    static let functions = Set("""
        sin cos tan cot sec csc sinh cosh tanh coth arcsin arccos arctan log ln lg exp arg deg dim hom ker
        """.split(whereSeparator: \.isWhitespace).map(String.init))
    static let functionsWithLimits: [String: String] = [
        "lim": "lim", "max": "max", "min": "min", "sup": "sup", "inf": "inf", "det": "det", "gcd": "gcd", "Pr": "Pr",
        "limsup": "lim sup", "liminf": "lim inf",
    ]

    static let accents: [String: String] = [
        "hat": "\u{302}", "widehat": "\u{302}", "tilde": "\u{303}", "widetilde": "\u{303}", "bar": "\u{304}", "vec": "\u{20D7}",
        "dot": "\u{307}", "ddot": "\u{308}", "dddot": "\u{20DB}", "check": "\u{30C}", "breve": "\u{306}", "acute": "\u{301}",
        "grave": "\u{300}", "mathring": "\u{30A}",
    ]

    /// Widths in em.
    static let spaces: [String: Double] = [
        ",": 3 / 18, "thinspace": 3 / 18, ":": 4 / 18, ">": 4 / 18, "medspace": 4 / 18, ";": 5 / 18, "thickspace": 5 / 18,
        "!": -3 / 18, "negthinspace": -3 / 18, " ": 0.25, "quad": 1, "qquad": 2, "enspace": 0.5,
    ]

    private static let lists: [(MathClass, String)] = [
        (.ordinary, """
            alpha α beta β gamma γ delta δ epsilon ϵ varepsilon ε zeta ζ eta η theta θ vartheta ϑ iota ι kappa κ varkappa ϰ
            lambda λ mu μ nu ν xi ξ omicron ο pi π varpi ϖ rho ρ varrho ϱ sigma σ varsigma ς tau τ upsilon υ phi ϕ varphi φ
            chi χ psi ψ omega ω Gamma Γ Delta Δ Theta Θ Lambda Λ Xi Ξ Pi Π Sigma Σ Upsilon Υ Phi Φ Psi Ψ Omega Ω
            infty ∞ partial ∂ nabla ∇ hbar ℏ ell ℓ Re ℜ Im ℑ aleph ℵ beth ℶ wp ℘ imath ı jmath ȷ emptyset ∅ varnothing ∅
            forall ∀ exists ∃ nexists ∄ neg ¬ lnot ¬ top ⊤ bot ⊥ angle ∠ measuredangle ∡ triangle △ square □ blacksquare ■
            Box □ diamondsuit ♢ heartsuit ♡ clubsuit ♣ spadesuit ♠ flat ♭ sharp ♯ natural ♮ prime ′ degree ° checkmark ✓
            % % $ $ # # & & _ _ { { } } | ‖ vert | Vert ‖ backslash \\ pounds £ S § P ¶ dag † qed ∎ complement ∁ vdots ⋮ ddots ⋱
            """),
        (.op, """
            sum ∑ prod ∏ coprod ∐ int ∫ iint ∬ iiint ∭ oint ∮ oiint ∯ bigcup ⋃ bigcap ⋂ bigsqcup ⨆ bigvee ⋁ bigwedge ⋀
            bigoplus ⨁ bigotimes ⨂ bigodot ⨀ biguplus ⨄
            """),
        (.binary, """
            pm ± mp ∓ times × div ÷ cdot ⋅ ast ∗ star ⋆ circ ∘ bullet ∙ cup ∪ cap ∩ sqcup ⊔ sqcap ⊓ uplus ⊎ vee ∨ lor ∨
            wedge ∧ land ∧ oplus ⊕ ominus ⊖ otimes ⊗ oslash ⊘ odot ⊙ setminus ∖ smallsetminus ∖ wr ≀ amalg ⨿ dagger † ddagger ‡
            diamond ⋄ bigtriangleup △ bigtriangledown ▽ ltimes ⋉ rtimes ⋊
            """),
        (.relation, """
            leq ≤ le ≤ geq ≥ ge ≥ neq ≠ ne ≠ ll ≪ gg ≫ lll ⋘ ggg ⋙ leqslant ⩽ geqslant ⩾ lesssim ≲ gtrsim ≳ equiv ≡ sim ∼
            simeq ≃ approx ≈ approxeq ≊ cong ≅ propto ∝ asymp ≍ doteq ≐ triangleq ≜ coloneqq ≔ prec ≺ succ ≻ preceq ⪯ succeq ⪰
            subset ⊂ supset ⊃ subseteq ⊆ supseteq ⊇ subsetneq ⊊ supsetneq ⊋ nsubseteq ⊈ sqsubseteq ⊑ sqsupseteq ⊒ in ∈ ni ∋
            notin ∉ mid ∣ nmid ∤ parallel ∥ nparallel ∦ perp ⟂ vdash ⊢ dashv ⊣ models ⊨ vDash ⊨ Vdash ⊩ bowtie ⋈
            to → rightarrow → leftarrow ← gets ← leftrightarrow ↔ Rightarrow ⇒ Leftarrow ⇐ Leftrightarrow ⇔ mapsto ↦
            longrightarrow ⟶ longleftarrow ⟵ longleftrightarrow ⟷ Longrightarrow ⟹ Longleftarrow ⟸ Longleftrightarrow ⟺
            implies ⟹ impliedby ⟸ iff ⟺ longmapsto ⟼ hookrightarrow ↪ hookleftarrow ↩ uparrow ↑ downarrow ↓ updownarrow ↕
            Uparrow ⇑ Downarrow ⇓ nearrow ↗ searrow ↘ swarrow ↙ nwarrow ↖ rightharpoonup ⇀ rightharpoondown ⇁
            rightleftharpoons ⇌ rightleftarrows ⇄ leadsto ⇝ nrightarrow ↛ nleftarrow ↚ nRightarrow ⇏ therefore ∴ because ∵
            colon :
            """),
        (.open, "langle ⟨ lfloor ⌊ lceil ⌈ lvert | lVert ‖ lbrace { lbrack ["),
        (.close, "rangle ⟩ rfloor ⌋ rceil ⌉ rvert | rVert ‖ rbrace } rbrack ]"),
        (.inner, "dots … ldots … cdots ⋯ dotsc … dotsb ⋯ dotsm ⋯ dotsi ⋯"),
    ]
}
