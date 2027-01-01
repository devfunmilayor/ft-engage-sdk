import Foundation

/// The messages of an open chat that hold `query`, in their words or a file's name. Deleted messages and system lines
/// are never matched.
public func searchMessages(_ messages: [ChatMessage], _ query: String) -> [ChatMessage] {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if q.isEmpty { return messages }
    return messages.filter {
        $0.deleted != true && !$0.isSystem && ($0.body.range(of: q, options: .caseInsensitive) != nil || $0.attachment?.name?.range(of: q, options: .caseInsensitive) != nil)
    }
}

/// Where `query` appears in `text`.
public func matchRanges(_ text: String, _ query: String) -> [Range<String.Index>] {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    var out: [Range<String.Index>] = []
    var from = text.startIndex
    while !q.isEmpty, let found = text.range(of: q, options: .caseInsensitive, range: from..<text.endIndex) {
        out.append(found)
        from = found.upperBound
    }
    return out
}
