/// The parts of an expression that DuckDB needs in another form, in the order of the output.
///
/// Every form here returned the same values as SQLite in both engines, or an error in DuckDB.
struct DuckDBSpelling {
    enum Part {
        case sql(String)
        case argument(Expression)
    }

    private static let notANumber = "CAST('nan' AS DOUBLE)"
    private static let upperCase = "'ABCDEFGHIJKLMNOPQRSTUVWXYZ'"
    private static let lowerCase = "'abcdefghijklmnopqrstuvwxyz'"

    /// Nil means that DuckDB reads the SQLite form with the same meaning, or that the form is invalid.
    static func parts(of expression: Expression) -> [Part]? {
        switch expression.syntax {
        case .binary(let lhs, let operation, let rhs):
            switch operation {
            // DuckDB divides by zero without NULL.
            case .divide: [.sql("("), .argument(lhs), .sql(" / nullif("), .argument(rhs), .sql(", 0))")]
            // SQLite cuts both sides to integers.
            case .remainder: [.sql("(")] + integer(lhs) + [.sql(" % nullif(")] + integer(rhs) + [.sql(", 0))")]
            // Small integers have 32 bits in DuckDB.
            case .shiftLeft, .shiftRight:
                [.sql("(")] + integer(lhs) + [.sql(" \(operation.rawValue) "), .argument(rhs), .sql(")")]
            case .is: [.sql("("), .argument(lhs), .sql(" IS NOT DISTINCT FROM "), .argument(rhs), .sql(")")]
            case .isNot: [.sql("("), .argument(lhs), .sql(" IS DISTINCT FROM "), .argument(rhs), .sql(")")]
            default: nil
            }
        case .like(let value, let pattern, let escape, let negated):
            // LIKE ignores the case of ASCII letters in SQLite only.
            [.sql("(")] + lower(value) + [.sql(negated ? " NOT LIKE " : " LIKE ")] + lower(pattern)
                + (escape.map { [.sql(" ESCAPE "), .argument($0)] } ?? []) + [.sql(")")]
        case .cast(let value, .integer): integer(value)
        case .cast(let value, .real): real(value)
        case .cast(let value, .text): [.sql("CAST("), .argument(value), .sql(" AS VARCHAR)")]
        case .function(let function, let arguments, distinct: false) where function.accepts(arguments.count):
            parts(of: function, arguments)
        case .mathFunction(let function, let arguments) where function.accepts(arguments.count):
            parts(of: function, arguments)
        case .percentileAggregate(let function, let arguments):
            switch function {
            case .median: [.sql("quantile_cont("), .argument(arguments[0]), .sql(", 0.5e0)")]
            case .percentile:
                [.sql("quantile_cont("), .argument(arguments[0]), .sql(", ("), .argument(arguments[1]), .sql(" / 100e0))")]
            case .continuous:
                [.sql("quantile_cont("), .argument(arguments[0]), .sql(", "), .argument(arguments[1]), .sql(")")]
            case .discrete: nil
            }
        default: nil
        }
    }

    private static func parts(of function: SQLFunction, _ arguments: [Expression]) -> [Part]? {
        switch function {
        // lower and upper change ASCII letters only.
        case .lower: return lower(arguments[0])
        case .upper: return [.sql("translate("), .argument(arguments[0]), .sql(", \(lowerCase), \(upperCase))")]
        // Without a second argument DuckDB also removes other spaces.
        case .trim, .leftTrim, .rightTrim:
            guard arguments.count == 1 else { return nil }
            return [.sql("\(function.sqlName)("), .argument(arguments[0]), .sql(", ' ')")]
        case .octetLength: return [.sql("strlen("), .argument(arguments[0]), .sql(")")]
        // An empty text has no first character.
        case .unicode: return [.sql("nullif(unicode("), .argument(arguments[0]), .sql("), -1)")]
        case .round:
            return [.sql("round(")] + real(arguments[0])
                + arguments.dropFirst().flatMap { [.sql(", "), .argument($0)] } + [.sql(")")]
        case .iif, .ifFunction:
            var parts = [Part.sql("(CASE")]
            for index in stride(from: 0, to: arguments.count - 1, by: 2) {
                parts += [.sql(" WHEN "), .argument(arguments[index]), .sql(" THEN "), .argument(arguments[index + 1])]
            }
            if arguments.count % 2 == 1 { parts += [.sql(" ELSE "), .argument(arguments[arguments.count - 1])] }
            return parts + [.sql(" END)")]
        case .date, .time, .dateTime, .unixEpoch, .strftime: return date(function, arguments)
        default: return nil
        }
    }

    private static func parts(of function: MathFunction, _ arguments: [Expression]) -> [Part]? {
        switch function {
        // SQLite returns NULL where these have no value.
        case .acos, .acosh, .asin, .atanh, .sqrt, .pow, .power:
            [.sql("nullif(\(function.rawValue)(")]
                + arguments.enumerated().flatMap { index, value in
                    index == 0 ? [.argument(value)] : [.sql(", "), .argument(value)]
                } + [.sql("), \(notANumber))")]
        case .ln, .log, .log10, .log2:
            [.sql("nullif(\(function.rawValue)(nullif("), .argument(arguments[0]), .sql(", 0)), \(notANumber))")]
        default: nil
        }
    }

    private static func lower(_ value: Expression) -> [Part] {
        [.sql("translate("), .argument(value), .sql(", \(upperCase), \(lowerCase))")]
    }

    private static func real(_ value: Expression) -> [Part] {
        [.sql("CAST("), .argument(value), .sql(" AS DOUBLE)")]
    }

    /// DuckDB rounds in this cast, SQLite cuts.
    private static func integer(_ value: Expression) -> [Part] {
        [.sql("CAST(trunc("), .argument(value), .sql(") AS BIGINT)")]
    }

    // MARK: Dates

    /// Nil when the arguments have no checked form.
    ///
    /// The pattern admits what both engines read alike. Anything else becomes an empty text,
    /// which the cast to a timestamp refuses with an error instead of a wrong date.
    static func date(_ function: SQLFunction, _ arguments: [Expression]) -> [Part]? {
        var arguments = arguments[...]
        var format: Expression?
        if function == .strftime {
            guard let first = arguments.popFirst(), case .literal(.text(let text)) = first.syntax, isChecked(format: text) else {
                return nil
            }
            format = first
        }
        guard let value = arguments.popFirst() else { return nil }
        var before = ""
        var after = ""
        for argument in arguments {
            guard case .literal(.text(let text)) = argument.syntax, let modifier = modifier(text) else { return nil }
            before = modifier.before + before
            after += modifier.after
        }
        let ending: [Part]
        switch function {
        case .date: (before, ending) = ("strftime(" + before, [.sql(after + ", '%Y-%m-%d')")])
        case .time: (before, ending) = ("strftime(" + before, [.sql(after + ", '%H:%M:%S')")])
        case .dateTime: (before, ending) = ("strftime(" + before, [.sql(after + ", '%Y-%m-%d %H:%M:%S')")])
        case .unixEpoch: (before, ending) = ("CAST(floor(epoch(" + before, [.sql(after + ")) AS BIGINT)")])
        case .strftime:
            guard let format else { return nil }
            (before, ending) = ("strftime(" + before, [.sql(after + ", "), .argument(format), .sql(")")])
        default: return nil
        }
        return [
            .sql(before + "CAST(regexp_extract(CAST("), .argument(value),
            .sql(" AS VARCHAR), '^[0-9]{4}-[0-9]{2}-[0-9]{2}([ T][0-9]{2}:[0-9]{2}(:[0-9]{2}(\\.[0-9]+)?)?)?$') AS TIMESTAMP)"),
        ] + ending
    }

    private static func isChecked(format: String) -> Bool {
        var bytes = Array(format.utf8)[...]
        guard !bytes.isEmpty else { return false }
        while let byte = bytes.popFirst() {
            guard byte == UInt8(ascii: "%") else { continue }
            guard let specifier = bytes.popFirst(), "YmdHMSTjwuWUVIp%".utf8.contains(specifier) else { return false }
        }
        return true
    }

    /// `start of day`, `start of month`, `start of year`, or a count of days, hours, minutes or seconds.
    /// Months and years are missing: SQLite moves 31 January by a month to March, DuckDB to February.
    private static func modifier(_ text: String) -> (before: String, after: String)? {
        for unit in ["day", "month", "year"] where text == "start of \(unit)" {
            return ("date_trunc('\(unit)', ", ")")
        }
        let words = text.split(separator: " ", omittingEmptySubsequences: false)
        guard words.count == 2, let count = Int32(words[0]) else { return nil }
        let unit = words[1].hasSuffix("s") ? words[1].dropLast() : words[1]
        guard ["day", "hour", "minute", "second"].contains(unit) else { return nil }
        return ("(", " + INTERVAL '\(count) \(unit)s')")
    }
}
