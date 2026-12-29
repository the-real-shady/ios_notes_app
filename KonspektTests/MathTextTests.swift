import XCTest
import SwiftUI
@testable import Konspekt

@MainActor
final class MathTextTests: XCTestCase {
    func testInlineMathFitsTextLine() throws {
        for size: CGFloat in [15, 16, 18, 23] {
            for latex in [#"\lim_{x \to +\infty} f(x)"#, #"\sum_{n=1}^{\infty} \frac{1}{n^p}"#,
                          #"\int_1^{+\infty} f(x)\,dx"#, #"\frac{1}{\sqrt{n}}"#] {
                let inline = try XCTUnwrap(MathTypesetter.attachment(latex, size: size, display: false, color: .black))
                let block = try XCTUnwrap(MathTypesetter.attachment(latex, size: size, display: true, color: .black))
                XCTAssertLessThanOrEqual(inline.bounds.height, ceil(size * 1.5), latex)
                XCTAssertLessThan(inline.bounds.height, block.bounds.height, latex)
                XCTAssertLessThan(inline.bounds.minY, 0)
                XCTAssertGreaterThan(inline.bounds.maxY, 0)
            }
        }
    }

    func testRussianCases() {
        let source = #"\int_1^{+\infty} \frac{dx}{x^p} = \begin{cases} \text{сходится}, & p > 1 \\ \text{расходится}, & p \le 1 \end{cases}"#
        for display in [true, false] {
            let parts = MathTypesetter.segments(display ? source : "$\(source)$", display: display)
            let math = parts.filter(\.math).map(\.value)
            XCTAssertEqual(math, [#"\int_1^{+\infty} \frac{dx}{x^p} ="#, "p > 1", #"p \le 1"#])
            let labels = parts.filter { !$0.math }.map(\.value).joined()
            XCTAssertTrue(labels.contains("сходится") && labels.contains("расходится"))
            for part in math {
                XCTAssertNotNil(MathTypesetter.attachment(MathTypesetter.normalize(part), size: 17, display: display, color: .black))
            }
        }
        let pure = #"\begin{cases} x & x>0 \\ 0 & x\le 0 \end{cases}"#
        XCTAssertEqual(MathTypesetter.segments(pure, display: true).map(\.value), [pure])
    }

    func testInlineAndDisplay() {
        let parts = MathTypesetter.segments(#"Если $a_n > 0$, то \(\sum a_n\). Далее \[\sqrt{x}\] и $$x^2$$."#, display: false)
        XCTAssertEqual(parts.filter(\.math).map(\.value), ["a_n > 0", #"\sum a_n"#, #"\sqrt{x}"#, "x^2"])
        for src in [#"\frac{1}{\sqrt{k}}"#, #"\lim_{n\to\infty} a_n"#, "∑_{n=1}^∞ a_n", "ⁿ√a_n", "αₙ² ≤ 1"] {
            let latex = MathTypesetter.normalize(src)
            XCTAssertNotNil(MathTypesetter.attachment(latex, size: 17, display: true, color: .black), src)
        }
    }

    func testLegacyAndWrapping() {
        XCTAssertEqual(MathTypesetter.normalize("ⁿ√a_n"), #"\sqrt[n]{a_n}"#)
        XCTAssertEqual(MathTypesetter.normalize("1 / (1 - q)"), #"\frac{1}{1 - q}"#)
        let equation = #"\sum_{k=1}^n a_k = \frac{x}{y}"#
        let runs = MathTypesetter.splitEquation(equation)
        XCTAssertEqual(runs.count, 2)
        XCTAssertEqual(runs.joined(), equation)
    }

    func testCasesAndNegatedArrow() {
        let cases = #"\begin{cases} x, & x > 0 \\ 0, & x \le 0 \end{cases}"#
        XCTAssertEqual(MathTypesetter.splitEquation(cases), [cases])
        let parts = MathTypesetter.segments(#"$a_n \not\to 0$"#, display: false)
        XCTAssertEqual(parts.map(\.value), ["a_n", " ↛ ", "0"])
        XCTAssertEqual(parts.map(\.math), [true, false, true])
    }

    func testProseInsideScalableParentheses() {
        let value = #"\left(\sum a_n \text{ сходится } \iff \sum b_n \text{ сходится }\right)"#
        let runs = MathTypesetter.segments(value, display: true)
        XCTAssertEqual(runs.filter(\.math).map(\.value), [#"(\sum a_n"#, #"\iff \sum b_n"#, ")"])
        for part in runs where part.math {
            XCTAssertNotNil(MathTypesetter.attachment(part.value, size: 18, display: true, color: .black))
        }
    }

    func testMixedAndInvalid() {
        let parts = MathTypesetter.segments(#"Ряд ∑ a_n \text{ сходится } при p > 1."#, display: false)
        XCTAssertEqual(parts.filter(\.math).map(\.value), ["∑ a_n", "p > 1"])
        XCTAssertNil(MathTypesetter.attachment(#"\frac{a}{b"#, size: 17, display: false, color: .black))
        XCTAssertEqual(MathTypesetter.segments("Курс лекций", display: false).first?.math, false)
    }
}
