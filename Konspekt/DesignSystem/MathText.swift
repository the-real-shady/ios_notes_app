import SwiftUI
import SwiftMath

/// Keep the original string for search, editing and VoiceOver.
struct MathText: View {
    let source: String
    let size: CGFloat
    var display = false

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let color = UIColor(AppStyle.ink).resolvedColor(with: UITraitCollection(
            userInterfaceStyle: scheme == .dark ? .dark : .light))
        Group {
            if display, let image = MathTypesetter.singleFormula(source, size: size, color: color) {
                Image(uiImage: image).renderingMode(.original).resizable()
                    .aspectRatio(contentMode: .fit).frame(maxWidth: image.size.width)
            } else {
                let text = MathTypesetter.text(source, size: size, display: display, color: color)
                    .fixedSize(horizontal: false, vertical: true)
                if #available(iOS 26, *), !display {
                    text.lineHeight(.exact(points: ceil(size * 1.6)))
                } else {
                    text.lineSpacing(display ? 6 : 3)
                }
            }
        }
        .accessibilityLabel(Text(verbatim: source))
    }
}

enum MathTypesetter {
    private static let cache: NSCache<NSString, NSTextAttachment> = {
        // Configure SwiftMath once, before the first image is rendered.
        MTLayoutConventions.current = .tex
        let cache = NSCache<NSString, NSTextAttachment>()
        cache.totalCostLimit = 12 * 1024 * 1024
        return cache
    }()

    static func singleFormula(_ source: String, size: CGFloat, color: UIColor) -> UIImage? {
        let parts = segments(source, display: true)
        guard parts.count == 1, let part = parts.first, part.math,
              let image = attachment(normalize(part.value), size: size, display: true, color: color)?.image,
              image.size.width <= 305 else { return nil }
        return image
    }

    static func text(_ source: String, size: CGFloat, display: Bool, color: UIColor) -> Text {
        var result = Text("")
        for part in segments(source, display: display) {
            guard part.math else { result = result + Text(verbatim: part.value); continue }
            let latex = normalize(part.value)
            let rendered = attachment(latex, size: size, display: display, color: color)
            guard let rendered, rendered.bounds.width > (display ? 250 : 235) else {
                result = result + fragment(rendered, fallback: part.value)
                continue
            }
            let pieces = splitEquation(latex)
            for (index, piece) in pieces.enumerated() {
                if index > 0 { result = result + Text("\u{200B}") }
                var item = attachment(piece, size: size, display: display, color: color)
                if let width = item?.bounds.width, width > (display ? 250 : 235) {
                    item = attachment(piece, size: max(13, size * (display ? 250 : 235) / width), display: display, color: color)
                }
                result = result + fragment(item, fallback: piece)
            }
        }
        return result
    }

    private static func fragment(_ item: NSTextAttachment?, fallback: String) -> Text {
        guard let item, let image = item.image else { return Text(verbatim: fallback) }
        return Text(Image(uiImage: image).renderingMode(.original)).baselineOffset(item.bounds.minY)
    }

    static func attachment(_ latex: String, size: CGFloat, display: Bool, color: UIColor) -> NSTextAttachment? {
        guard !latex.isEmpty, latex.count <= 512, balanced(latex) else { return nil }
        let key = "\(size)|\(display)|\(color)|\(latex)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        // SwiftMath enlarges operators even in text mode. Script style avoids
        // the larger glyph, with a font adjustment to keep the operands legible.
        let compact = !display && latex.range(
            of: #"\\(?:int|iint|iiint|oint|sum|prod)(?![a-zA-Z])"#, options: .regularExpression
        ) != nil
        var math = MathImage(latex: compact ? #"\scriptstyle "# + latex : latex,
                             fontSize: compact ? size * 1.45 : size,
                             textColor: color, labelMode: display ? .display : .text)
        math.contentInsets = UIEdgeInsets(top: display ? 3 : 1, left: 1, bottom: display ? 2 : 1, right: 1)
        let (_, bitmap, layout) = math.asImage()
        guard let bitmap, let layout else { return nil }

        // Scale the baseline with the image. Keep unusually tall expressions
        // readable even if a nested fraction needs extra space.
        var image = bitmap
        let height = size * 1.45
        if !display, bitmap.size.height > height, let pixels = bitmap.cgImage {
            let ratio = max(0.8, height / bitmap.size.height)
            image = UIImage(cgImage: pixels, scale: bitmap.scale / ratio, orientation: .up)
        }
        let descent = (layout.descent + math.contentInsets.bottom) * image.size.height / bitmap.size.height
        let item = NSTextAttachment()
        item.image = image
        item.bounds = CGRect(origin: CGPoint(x: 0, y: -descent), size: image.size)
        cache.setObject(item, forKey: key, cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4))
        return item
    }

    private static func balanced(_ s: String) -> Bool {
        var depth = 0
        var escaped = false
        for c in s {
            if escaped { escaped = false; continue }
            if c == "\\" { escaped = true }
            if c == "{" { depth += 1 }
            if c == "}" { depth -= 1 }
            if !(0...24).contains(depth) { return false }
        }
        return depth == 0 && !escaped
    }

    // Keep indices, fractions and paired TeX delimiters intact.
    private static let breaks = try! NSRegularExpression(
        pattern: #"\\(?:begin|end)\{[a-zA-Z*]+\}|[{}]|(?<!\\)[=<>;,](?!:)|\\(?:Rightarrow|Leftrightarrow|implies|iff|land|geq|leq|left|right)\b"#)

    static func splitEquation(_ s: String) -> [String] {
        var pieces = [String]()
        var start = s.startIndex
        var depth = 0
        for match in breaks.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let range = Range(match.range, in: s) else { continue }
            let token = s[range]
            if token.hasPrefix(#"\begin{"#) { depth += 1; continue }
            if token.hasPrefix(#"\end{"#) { depth -= 1; continue }
            switch token {
            case "{", #"\left"#: depth += 1
            case "}", #"\right"#: depth -= 1
            default:
                if depth == 0, range.lowerBound > start {
                    pieces.append(String(s[start..<range.upperBound]))
                    start = range.upperBound
                }
            }
        }
        if start < s.endIndex { pieces.append(String(s[start...])) }
        return pieces
    }

    // Older notes mix Unicode, unmarked TeX and Russian prose.
    private static let delimiters = try! NSRegularExpression(
        pattern: #"(?s)\$\$(.+?)\$\$|\\\((.+?)\\\)|\\\[(.+?)\\\]|(?<!\\)\$([^$\n]+)\$"#)
    private static let prose = try! NSRegularExpression(pattern: #"\\text\{([^{}]*)\}|\\not\s*\\(?:to|rightarrow)\b|[А-Яа-яЁё]+|[⎧⎨⎪⎩]|\n"#)

    // SwiftMath needs a complete environment, but Russian labels use the system font.
    private static func expandTextCases(_ source: String) -> String {
        guard let start = source.range(of: #"\begin{cases}"#),
              let end = source.range(of: #"\end{cases}"#, range: start.upperBound..<source.endIndex) else { return source }
        let body = String(source[start.upperBound..<end.lowerBound])
        guard body.range(of: #"\\text\{|[А-Яа-яЁё]"#, options: .regularExpression) != nil,
              !body.contains(#"\begin"#) else { return source }
        let rows = body.components(separatedBy: #"\\"#)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard rows.count > 1 else { return source }
        let lines = rows.enumerated().map { index, row in
            let brace = index == 0 ? "⎧" : index == rows.count - 1 ? "⎩" : index == rows.count / 2 ? "⎨" : "⎪"
            return brace + "  " + row.replacingOccurrences(of: "&", with: "  ")
        }
        let prefix = source[..<start.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        return (prefix.isEmpty ? "" : prefix + "\n") + lines.joined(separator: "\n") + source[end.upperBound...]
    }

    static func segments(_ source: String, display: Bool) -> [(value: String, math: Bool)] {
        var parts = [(String, Bool)]()
        func append(_ s: String, math: Bool) {
            guard !s.isEmpty else { return }
            if !math, parts.last?.1 == false { parts[parts.count-1].0 += s }
            else { parts.append((s, math)) }
        }
        func mixed(_ input: String, force: Bool) {
            let rawSource = expandTextCases(input)
            // When prose splits a pair across images, keep both visible delimiters
            // but remove the sizing commands that require a single TeX group.
            let s = rawSource.contains(#"\left"#) && rawSource.contains(#"\right"#)
                && prose.firstMatch(in: rawSource, range: NSRange(rawSource.startIndex..., in: rawSource)) != nil
                ? rawSource.replacingOccurrences(of: #"\\(?:left|right)(?=[()\[\]|])"#,
                                                 with: "", options: .regularExpression)
                : rawSource
            func candidate(_ raw: String) {
                let trim = CharacterSet(charactersIn: " \t.,:;?—–")
                let value = raw.trimmingCharacters(in: trim)
                guard !value.isEmpty, let range = raw.range(of: value),
                      force || value.range(of: #"[\\_^∑√∞∫α-ωΑ-Ω≠→⇔⇒∃∀∈⩾⩽≥≤=<>ⁿ²³₀-₉]|^\(?[a-cSCA][nk0-9]\)?$|^[A-Za-z]$|\d\s*/\s*[(a-z0-9]"#, options: .regularExpression) != nil
                else { append(raw, math: false); return }
                append(String(raw[..<range.lowerBound]), math: false)
                append(value, math: true)
                append(String(raw[range.upperBound...]), math: false)
            }
            var cursor = s.startIndex
            for match in prose.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                guard let r = Range(match.range, in: s) else { continue }
                candidate(String(s[cursor..<r.lowerBound]))
                // SwiftMath does not implement \not\to. Preserve the negation as a text glyph.
                let label = s[r].hasPrefix(#"\not"#) ? "↛" : String(s[Range(match.range(at: 1), in: s) ?? r])
                append(label, math: false)
                cursor = r.upperBound
            }
            candidate(String(s[cursor...]))
        }
        var cursor = source.startIndex
        let matches = delimiters.matches(in: source, range: NSRange(source.startIndex..., in: source))
        for match in matches {
            guard let r = Range(match.range, in: source) else { continue }
            append(String(source[cursor..<r.lowerBound]), math: false)
            if let inner = (1..<match.numberOfRanges).compactMap({ Range(match.range(at: $0), in: source) }).first {
                mixed(String(source[inner]), force: true)
            }
            cursor = r.upperBound
        }
        if matches.isEmpty { mixed(source, force: display) }
        else { append(String(source[cursor...]), math: false) }
        return parts
    }

    private static let symbols: [Character: String] = [
        "∑":"sum","∫":"int","∞":"infty","∈":"in","∃":"exists","∀":"forall","→":"to",
        "↑":"uparrow","⇒":"Rightarrow","⇔":"Leftrightarrow","·":"cdot","…":"ldots",
        "⩾":"geq","≥":"geq","⩽":"leq","≤":"leq","≠":"neq","≈":"approx","~":"sim",
        "ℝ":"mathbb{R}","ℕ":"mathbb{N}","ℂ":"mathbb{C}","ℤ":"mathbb{Z}",
        "α":"alpha","β":"beta","γ":"gamma","δ":"delta","ε":"varepsilon","λ":"lambda",
        "μ":"mu","π":"pi","θ":"theta","σ":"sigma","φ":"phi","ω":"omega","√":"sqrt"
    ]

    static func normalize(_ value: String) -> String {
        if value.contains("\\") && value.unicodeScalars.allSatisfy({ $0.isASCII }) { return value }
        var s = value.replacingOccurrences(of: "<=>", with: "⇔").replacingOccurrences(of: "=>", with: "⇒")
            .replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "ⁿ√", with: #"\sqrt[n]"#)
        for (pattern, replacement) in [
            (#"(?<![a-zA-Z\\])(lim|ln|sin|cos|log|tan)(?![a-zA-Z])"#, #"\\$1 "#),
            (#"(?<![a-zA-Z])([a-c])n - \1n-1(?!\d)"#, "$1_n - $1_{n-1}"),
            (#"\(([^()]+)\)\s*/\s*\(([^()]+)\)(?![!\^/])"#, #"\\frac{$1}{$2}"#),
            (#"(?<![\w/])([0-9]+)\s*/\s*\(([^()]+)\)(?![\^/])"#, #"\\frac{$1}{$2}"#),
            (#"√\(([^()]*)\)"#, #"√{$1}"#),
            (#"(√|\\sqrt\[n\])([a-zA-Z]_[a-zA-Z0-9])"#, "$1{$2}"),
            (#"(?<![a-zA-Z\\])([a-cSCA])([nk0-9])(?![a-zA-Z])"#, "$1_$2")
        ] { s = s.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression) }
        let digits = "0123456789n+-"
        for (characters, marker) in [("⁰¹²³⁴⁵⁶⁷⁸⁹ⁿ⁺⁻","^"), ("₀₁₂₃₄₅₆₇₈₉ₙ₊₋","_")] {
            guard s.contains(where: { characters.contains($0) }) else { continue }
            let map = Dictionary(uniqueKeysWithValues: zip(characters, digits))
            for match in s.matches(of: try! Regex("[\(characters)]+")).reversed() {
                let script = String(s[match.range].compactMap { map[$0] })
                s.replaceSubrange(match.range, with: marker + "{" + script + "}")
            }
        }
        return s.map { symbols[$0].map { "\\" + $0 + " " } ?? String($0) }.joined().trimmingCharacters(in: .whitespaces)
    }
}
