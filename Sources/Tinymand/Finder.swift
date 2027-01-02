import SwiftUI
import HubCore

extension Store {
    struct Found { var items: [Tool]; var hint: String? }
    /// Exact words first. Only when they find nothing is the request read as a sentence.
    func find(_ text: String, in items: [Tool]) -> Found {
        // A common ancestor such as /var/folders must not add unrelated hits for "old".
        let direct=items.filter { $0.matches(text,includingFolders:false) }
        if !direct.isEmpty {return Found(items:direct,hint:nil)}
        let words=text.split(whereSeparator:{$0.isWhitespace})
        let literal = items.filter { t in
            guard t.matches(text) else {return false}
            return words.allSatisfy { part in
                part.contains("/") || t.matches(String(part),includingFolders:false) ||
                t.files.contains(where:{$0.split(separator:"/").contains(where:{$0.caseInsensitiveCompare(String(part)) == .orderedSame})})
            }
        }
        if !literal.isEmpty { return Found(items:literal,hint:nil) }
        let ask = Ask(text)
        let answer = ask.answer(items,known)
        if answer.items.isEmpty { return Found(items:[],hint:nil) }
        if answer.loose { return Found(items:answer.items,hint:L("没有完全对上的，这些最接近")) }
        let said = [ask.phrase,ask.source.map { name in assistants.first { $0.lowercased().hasPrefix(name) } ?? name.capitalized },ask.state.map { L($0.rawValue) }].compactMap { $0 } + ask.words
        return Found(items:answer.items,hint:L("按“%@”找到的",said.joined(separator:" · ")))
    }
    private var known: Ask.Known {
        once("known") {
            Ask.Known(facts:facts,usage:Dictionary(uniqueKeysWithValues:data.items.map { ($0.id,data.usage($0)) }),
                      running:Set(data.items.filter(active).map(\.id)),failed:Set(data.items.filter { lastRecord($0.id)?.failed == true }.map(\.id)),
                      pending:Set(data.items.filter(pending).map(\.id)))
        }
    }
    /// For the pad: everything except tools that were put away.
    func padSearch(_ text: String) -> Found {
        once("find " + text) {
            var found = find(text,in:data.items.filter { !$0.isArchived })
            if found.hint == nil {
                found.items.sort { data.isPinned($0) != data.isPinned($1) ? data.isPinned($0) : $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            }
            return found
        }
    }
    /// Shown above the results in the management window.
    var searchHint: String? { once("hint") { query.trimmingCharacters(in:.whitespaces).isEmpty ? nil : find(query,in:data.items.filter { includes($0,in:scope) }).hint } }
}
