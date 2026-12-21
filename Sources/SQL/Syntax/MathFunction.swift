/// SQLite's optional math functions (`SQLITE_ENABLE_MATH_FUNCTIONS`), admitted by
/// the G-EXT engine-extension profile. Syntax admission only: whether the engine
/// was compiled with them is a separate native check.
public enum MathFunction: String, Sendable, CaseIterable {
    /// acos(x).
    case acos
    /// acosh(x).
    case acosh
    /// asin(x).
    case asin
    /// asinh(x).
    case asinh
    /// atan(x).
    case atan
    /// atan2(y, x).
    case atan2
    /// atanh(x).
    case atanh
    /// ceil(x).
    case ceil
    /// ceiling(x).
    case ceiling
    /// cos(x).
    case cos
    /// cosh(x).
    case cosh
    /// degrees(x).
    case degrees
    /// exp(x).
    case exp
    /// floor(x).
    case floor
    /// ln(x).
    case ln
    /// log(x) (base 10) or log(base, x).
    case log
    /// log10(x).
    case log10
    /// log2(x).
    case log2
    /// mod(x, y).
    case mod
    /// pi().
    case pi
    /// pow(x, y).
    case pow
    /// power(x, y).
    case power
    /// radians(x).
    case radians
    /// sin(x).
    case sin
    /// sinh(x).
    case sinh
    /// sqrt(x).
    case sqrt
    /// tan(x).
    case tan
    /// tanh(x).
    case tanh
    /// trunc(x).
    case trunc

    func accepts(_ count: Int) -> Bool {
        switch self {
        case .pi: count == 0
        case .atan2, .mod, .pow, .power: count == 2
        case .log: count == 1 || count == 2
        default: count == 1
        }
    }
}

/// SQLite's percentile aggregates (`SQLITE_ENABLE_PERCENTILE`). They are also
/// window functions; DISTINCT and argument ordering are not admitted. SQLite
/// checks at run time that the fraction or percentage is constant per group and
/// in range.
public enum PercentileFunction: String, Sendable, CaseIterable {
    /// median(value).
    case median
    /// percentile(value, percentage), with a percentage from 0 through 100.
    case percentile
    /// percentile_cont(value, fraction), with a fraction from 0 through 1, interpolated.
    case continuous = "percentile_cont"
    /// percentile_disc(value, fraction), with a fraction from 0 through 1, an input value.
    case discrete = "percentile_disc"

    var arity: Int { self == .median ? 1 : 2 }
}
