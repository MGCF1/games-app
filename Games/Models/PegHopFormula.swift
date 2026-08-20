import Foundation

/// A small, safe boolean-expression parser over the two grid coordinates `x` and `y` — powers
/// Peg Hop's formula-based cell coloring (e.g. "x % 2 == 0 and y % 2 == 0"). Deliberately
/// narrow grammar: integer literals, `x`/`y`, arithmetic (`+ - * %`), comparisons
/// (`== != < <= > >=`), logical `and`/`or` (also `&&`/`||`), unary minus, and parentheses
/// around arithmetic sub-expressions. `and` binds tighter than `or` (standard precedence), so
/// `a and b or c and d` reads as `(a and b) or (c and d)`; there's no parenthesized grouping
/// of whole boolean clauses — that would need a more ambiguous grammar than this one-pass
/// parser handles, so it's out of scope here.
///
/// `parse(_:)` returns `nil` for anything outside that grammar rather than throwing or
/// crashing, so a malformed formula typed by the user just fails to compile instead of taking
/// down the app — this is why it's a hand-written parser rather than `NSPredicate(format:)`,
/// which raises an uncatchable Objective-C exception on bad input.
struct PegHopFormula {
    private let root: BoolExpr

    /// Evaluates the compiled formula against one grid cell.
    func matches(x: Int, y: Int) -> Bool {
        root.evaluate(x: x, y: y)
    }

    static func parse(_ source: String) -> PegHopFormula? {
        let tokens = Lexer.tokenize(source)
        guard !tokens.isEmpty else { return nil }
        var parser = Parser(tokens: tokens)
        guard let expr = parser.parseOr(), parser.isAtEnd else { return nil }
        return PegHopFormula(root: expr)
    }

    // MARK: - AST

    private indirect enum BoolExpr {
        case comparison(IntExpr, Comparator, IntExpr)
        case and(BoolExpr, BoolExpr)
        case or(BoolExpr, BoolExpr)

        func evaluate(x: Int, y: Int) -> Bool {
            switch self {
            case .comparison(let lhs, let op, let rhs):
                return op.apply(lhs.evaluate(x: x, y: y), rhs.evaluate(x: x, y: y))
            case .and(let a, let b):
                return a.evaluate(x: x, y: y) && b.evaluate(x: x, y: y)
            case .or(let a, let b):
                return a.evaluate(x: x, y: y) || b.evaluate(x: x, y: y)
            }
        }
    }

    private indirect enum IntExpr {
        case literal(Int)
        case variableX
        case variableY
        case negate(IntExpr)
        case add(IntExpr, IntExpr)
        case subtract(IntExpr, IntExpr)
        case multiply(IntExpr, IntExpr)
        case modulo(IntExpr, IntExpr)

        func evaluate(x: Int, y: Int) -> Int {
            switch self {
            case .literal(let value): return value
            case .variableX: return x
            case .variableY: return y
            case .negate(let e): return -e.evaluate(x: x, y: y)
            case .add(let a, let b): return a.evaluate(x: x, y: y) + b.evaluate(x: x, y: y)
            case .subtract(let a, let b): return a.evaluate(x: x, y: y) - b.evaluate(x: x, y: y)
            case .multiply(let a, let b): return a.evaluate(x: x, y: y) * b.evaluate(x: x, y: y)
            case .modulo(let a, let b):
                let divisor = b.evaluate(x: x, y: y)
                guard divisor != 0 else { return 0 }
                return a.evaluate(x: x, y: y) % divisor
            }
        }
    }

    private enum Comparator {
        case equal, notEqual, less, lessOrEqual, greater, greaterOrEqual

        func apply(_ lhs: Int, _ rhs: Int) -> Bool {
            switch self {
            case .equal: return lhs == rhs
            case .notEqual: return lhs != rhs
            case .less: return lhs < rhs
            case .lessOrEqual: return lhs <= rhs
            case .greater: return lhs > rhs
            case .greaterOrEqual: return lhs >= rhs
            }
        }
    }

    // MARK: - Lexer

    private enum Token: Equatable {
        case number(Int)
        case identifier(String)
        case symbol(String)
    }

    private enum Lexer {
        private static let multiCharSymbols = ["==", "!=", "<=", ">=", "&&", "||"]

        static func tokenize(_ source: String) -> [Token] {
            var tokens: [Token] = []
            let chars = Array(source.lowercased())
            var i = 0
            while i < chars.count {
                let c = chars[i]
                if c.isWhitespace {
                    i += 1
                    continue
                }
                if c.isNumber {
                    var digits = ""
                    while i < chars.count, chars[i].isNumber {
                        digits.append(chars[i])
                        i += 1
                    }
                    tokens.append(.number(Int(digits) ?? 0))
                    continue
                }
                if c.isLetter {
                    var word = ""
                    while i < chars.count, chars[i].isLetter {
                        word.append(chars[i])
                        i += 1
                    }
                    tokens.append(.identifier(word))
                    continue
                }
                if let multi = multiCharSymbols.first(where: { sym in
                    i + sym.count <= chars.count && String(chars[i..<(i + sym.count)]) == sym
                }) {
                    tokens.append(.symbol(multi))
                    i += multi.count
                    continue
                }
                tokens.append(.symbol(String(c)))
                i += 1
            }
            return tokens
        }
    }

    // MARK: - Parser

    private struct Parser {
        let tokens: [Token]
        var index = 0

        var isAtEnd: Bool { index >= tokens.count }
        private var current: Token? { isAtEnd ? nil : tokens[index] }

        private mutating func advance() -> Token? {
            guard !isAtEnd else { return nil }
            defer { index += 1 }
            return tokens[index]
        }

        private mutating func match(symbol: String) -> Bool {
            if case .symbol(let s) = current, s == symbol {
                index += 1
                return true
            }
            return false
        }

        private mutating func match(keyword: String) -> Bool {
            if case .identifier(let word) = current, word == keyword {
                index += 1
                return true
            }
            return false
        }

        // orExpr := andExpr (("or" | "||") andExpr)*
        mutating func parseOr() -> BoolExpr? {
            guard var left = parseAnd() else { return nil }
            while match(keyword: "or") || match(symbol: "||") {
                guard let right = parseAnd() else { return nil }
                left = .or(left, right)
            }
            return left
        }

        // andExpr := comparison (("and" | "&&") comparison)*
        private mutating func parseAnd() -> BoolExpr? {
            guard var left = parseComparison() else { return nil }
            while match(keyword: "and") || match(symbol: "&&") {
                guard let right = parseComparison() else { return nil }
                left = .and(left, right)
            }
            return left
        }

        // comparison := arith ("==" | "!=" | "<=" | ">=" | "<" | ">") arith
        private mutating func parseComparison() -> BoolExpr? {
            guard let left = parseArith() else { return nil }
            let comparators: [(String, Comparator)] = [
                ("==", .equal), ("!=", .notEqual),
                ("<=", .lessOrEqual), (">=", .greaterOrEqual),
                ("<", .less), (">", .greater)
            ]
            for (symbol, op) in comparators where match(symbol: symbol) {
                guard let right = parseArith() else { return nil }
                return .comparison(left, op, right)
            }
            return nil
        }

        // arith := term (("+" | "-") term)*
        private mutating func parseArith() -> IntExpr? {
            guard var left = parseTerm() else { return nil }
            while true {
                if match(symbol: "+") {
                    guard let right = parseTerm() else { return nil }
                    left = .add(left, right)
                } else if match(symbol: "-") {
                    guard let right = parseTerm() else { return nil }
                    left = .subtract(left, right)
                } else {
                    break
                }
            }
            return left
        }

        // term := factor (("*" | "%") factor)*
        private mutating func parseTerm() -> IntExpr? {
            guard var left = parseFactor() else { return nil }
            while true {
                if match(symbol: "*") {
                    guard let right = parseFactor() else { return nil }
                    left = .multiply(left, right)
                } else if match(symbol: "%") {
                    guard let right = parseFactor() else { return nil }
                    left = .modulo(left, right)
                } else {
                    break
                }
            }
            return left
        }

        // factor := NUMBER | "x" | "y" | "(" arith ")" | "-" factor
        private mutating func parseFactor() -> IntExpr? {
            if match(symbol: "-") {
                guard let inner = parseFactor() else { return nil }
                return .negate(inner)
            }
            if match(symbol: "(") {
                guard let inner = parseArith(), match(symbol: ")") else { return nil }
                return inner
            }
            switch advance() {
            case .number(let value): return .literal(value)
            case .identifier("x"): return .variableX
            case .identifier("y"): return .variableY
            default: return nil
            }
        }
    }
}
