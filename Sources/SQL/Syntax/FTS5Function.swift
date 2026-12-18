/// SQLite FTS5 auxiliary functions; the provider and query context remain native responsibilities.
public enum FTS5Function: String, Sendable {
    /// bm25(table[, weight...]).
    case bm25 = "bm25"
    /// highlight(table, column, prefix, suffix).
    case highlight = "highlight"
    /// snippet(table, column, prefix, suffix, ellipsis, tokenCount).
    case snippet = "snippet"
    /// fts5_get_locale(table, column).
    case getLocale = "fts5_get_locale"

    func accepts(_ count: Int) -> Bool {
        switch self {
        case .bm25: true
        case .highlight: count == 3
        case .snippet: count == 5
        case .getLocale: count == 1
        }
    }
}
