/// SQLite JSON and JSONB scalar signatures admitted by the experimental F2D profile.
public enum JSONFunction: String, Sendable {
    /// json(value), returning JSON text.
    case json = "json"
    /// jsonb(value), returning an opaque SQLite JSONB blob.
    case jsonb = "jsonb"
    /// json_valid(value[, flags]).
    case valid = "json_valid"
    /// json_error_position(value).
    case errorPosition = "json_error_position"
    /// json_extract(value[, path...]).
    case extract = "json_extract"
    /// jsonb_extract(value[, path...]).
    case binaryExtract = "jsonb_extract"
    /// json_array(value...).
    case array = "json_array"
    /// json_object(label, value, ...).
    case object = "json_object"
    /// jsonb_array(value...).
    case binaryArray = "jsonb_array"
    /// jsonb_object(label, value, ...).
    case binaryObject = "jsonb_object"

    func accepts(_ count: Int) -> Bool {
        switch self {
        case .json, .jsonb, .errorPosition: count == 1
        case .valid: count == 1 || count == 2
        case .extract, .binaryExtract: count >= 1
        case .array, .binaryArray: true
        case .object, .binaryObject: count.isMultiple(of: 2)
        }
    }
}
