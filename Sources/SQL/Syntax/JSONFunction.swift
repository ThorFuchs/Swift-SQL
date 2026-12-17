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
    /// json_insert(value, path, value, ...).
    case insert = "json_insert"
    /// jsonb_insert(value, path, value, ...).
    case binaryInsert = "jsonb_insert"
    /// json_set(value, path, value, ...).
    case set = "json_set"
    /// jsonb_set(value, path, value, ...).
    case binarySet = "jsonb_set"
    /// json_replace(value, path, value, ...).
    case jsonReplace = "json_replace"
    /// jsonb_replace(value, path, value, ...).
    case binaryReplace = "jsonb_replace"
    /// json_remove(value, path...).
    case remove = "json_remove"
    /// jsonb_remove(value, path...).
    case binaryRemove = "jsonb_remove"
    /// json_patch(value, patch).
    case patch = "json_patch"
    /// jsonb_patch(value, patch).
    case binaryPatch = "jsonb_patch"
    /// json_type(value[, path]).
    case type = "json_type"
    /// json_array_length(value[, path]).
    case arrayLength = "json_array_length"
    /// json_quote(value).
    case jsonQuote = "json_quote"
    /// json_pretty(value[, indentation]).
    case pretty = "json_pretty"

    func accepts(_ count: Int) -> Bool {
        switch self {
        case .json, .jsonb, .errorPosition, .jsonQuote: count == 1
        case .valid, .type, .arrayLength, .pretty: count == 1 || count == 2
        case .extract, .binaryExtract, .remove, .binaryRemove: count >= 1
        case .array, .binaryArray: true
        case .object, .binaryObject: count.isMultiple(of: 2)
        case .insert, .binaryInsert, .set, .binarySet, .jsonReplace, .binaryReplace: count >= 1 && !count.isMultiple(of: 2)
        case .patch, .binaryPatch: count == 2
        }
    }
}

/// SQLite JSON and JSONB aggregate names admitted by the F2D profile.
public enum JSONAggregateFunction: String, Sendable {
    /// json_group_array(value).
    case groupArray = "json_group_array"
    /// jsonb_group_array(value).
    case binaryGroupArray = "jsonb_group_array"
    /// json_group_object(label, value).
    case groupObject = "json_group_object"
    /// jsonb_group_object(label, value).
    case binaryGroupObject = "jsonb_group_object"
}

/// SQLite JSON table-valued functions admitted by the F2D profile.
public enum JSONTableFunction: String, Sendable {
    /// json_each(value[, path]).
    case each = "json_each"
    /// json_tree(value[, path]).
    case tree = "json_tree"
    /// jsonb_each(value[, path]).
    case binaryEach = "jsonb_each"
    /// jsonb_tree(value[, path]).
    case binaryTree = "jsonb_tree"

    func accepts(_ count: Int) -> Bool { count == 1 || count == 2 }
}
