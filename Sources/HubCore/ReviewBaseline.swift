import Foundation

/// A bounded list of literal facts seen at approval. No script bodies, arguments, environment or output.
public struct ReviewBaseline: Codable, Equatable, Sendable {
    public let mode: RunMode
    public let programs, dependencies, paths, risks: [String]

    public init(_ tool:Tool, scripts:[Script]) {
        mode = tool.mode
        var calls = Set<String>(), needs = Set<String>(), locations = Set(tool.files)
        let runtimes = Set(["python","python3","node","npm","pnpm","yarn","uv","ruby","docker","ffmpeg","brew","ollama","bun","deno","git","swift","java","npx","pip","pip3","rsync"])
        func add(_ token:String) {
            let word = token.trimmingCharacters(in:CharacterSet(charactersIn:"\"'"))
            guard word.range(of:#"^(?:/[A-Za-z0-9._+/-]+|[A-Za-z][A-Za-z0-9._+-]{0,47})$"#,options:.regularExpression) != nil else { return }
            let program = (word as NSString).lastPathComponent
            if word.contains("/") && word.count <= 250 { locations.insert(word) }
            if runtimes.contains(program) { needs.insert(program) }
            if !["if","fi","then","do","done","else","for","while","case","esac","in","export","local","return","exit","set"].contains(program) {
                calls.insert(program)
            }
        }
        for script in scripts {
            for (i,line) in script.source.split(separator:"\n").prefix(1500).enumerated() {
                let text = line.trimmingCharacters(in:.whitespaces)
                if text.contains("<<") { break } // Do not treat heredoc contents as commands.
                var parts = text.split(whereSeparator:\.isWhitespace).map(String.init)
                if i == 0 && text.hasPrefix("#!") {
                    let words = text.dropFirst(2).split(whereSeparator:\.isWhitespace)
                    if let head = words.first { add(String(head)) }
                    if words.first == "/usr/bin/env",words.count >= 2 { add(String(words[1])) }
                    continue
                }
                if ["exec","command","sudo"].contains(parts.first ?? "") { parts.removeFirst() }
                guard let command = parts.first,!command.hasPrefix("#") else { continue }
                add(command)
                if parts.count >= 2 && ["cd","source","bash","sh","zsh","python3","python","node","open"].contains((command as NSString).lastPathComponent) {
                    let path = parts[1].trimmingCharacters(in:CharacterSet(charactersIn:"\"'"))
                    if path.count < 250, path.range(of:#"^(?:/|\./|\.\./)[\p{L}0-9._+/-]+$"#,options:.regularExpression) != nil { locations.insert(path) }
                }
            }
        }
        programs = Array(calls.sorted().prefix(48))
        dependencies = needs.sorted()
        paths = Array(locations.sorted().prefix(48))
        risks = Set(scripts.flatMap(\.risks)).sorted()
    }

    public struct Change:Equatable,Sendable {
        public let field:String
        public let added,removed:[String]
    }
    public func changes(from previous:Self) -> [Change] {
        let pairs:[(String,[String],[String])] = [
            ("运行方式",[previous.mode.title],[mode.title]),("依赖",previous.dependencies,dependencies),
            ("调用程序",previous.programs,programs),("路径",previous.paths,paths),("风险类别",previous.risks,risks)]
        return pairs.compactMap { label,old,new in
            if old == new { return nil }
            return Change(field:label,added:new.filter { !old.contains($0) },removed:old.filter { !new.contains($0) })
        }
    }
}

public extension Tool {
    /// Validate syntax only. Never touch a registration's proposed output or probe a port here.
    func validateSuggestions() throws {
        try monitorConfig?.validate(port:port)
        if pagePath != nil || scriptOpensPage != nil {
            guard localPage != nil else { throw Issue("请填本地端口和以 / 开头的网页路径。") }
        }
        if let location = resultLocation {
            let p = location.path
            guard isScript, !isService, p.count <= 2048, p.hasPrefix("/"), p != "/",
                  p.rangeOfCharacter(from:.controlCharacters) == nil,
                  p == URL(fileURLWithPath:p,isDirectory:location.kind == .folder).standardizedFileURL.path else { throw Issue("结果位置无效。") }
        }
        if reportsResult == true && resultLocation?.kind != .folder { throw Issue("动态结果需要指定文件夹。") }
    }
}

public extension Catalog {
    /// No suggestions are applied to spaces until this particular tool has been reviewed.
    mutating func placeReviewed(_ id:UUID,acceptSuggestion:Bool = true) throws {
        guard let i = items.firstIndex(where:{ $0.id == id }), !items[i].approved.isEmpty else { return }
        let name = items[i].suggestedSpace?.trimmingCharacters(in:.whitespacesAndNewlines)
        items[i].suggestedSpace = nil
        if let name, acceptSuggestion {
            let prior = activeSpace
            if let idx = spaces.firstIndex(where:{ $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
                if !spaces[idx].toolIDs.contains(id) { workspaces?[idx].toolIDs.append(id) }
            } else { try updateSpace(id:nil,name:name,members:[id]) }
            activeSpace = prior
        } else if arrivals?.contains(id) == true { pin([id]) }
        settle(id)
    }

    /// Move in the current space without shuffling archived members or other spaces.
    mutating func moveKey(_ id:UUID,to offset:Int,in space:UUID?) {
        guard activeSpace == space else { return }
        var ids = pinned.map(\.id)
        guard let index = ids.firstIndex(of:id),ids.indices.contains(offset),index != offset else { return }
        ids.remove(at:index)
        ids.insert(id,at:offset)
        if let idx = spaces.firstIndex(where:{ $0.id == space }) {
            let visible = Set(ids)
            var order = ids.makeIterator()
            let next = spaces[idx].toolIDs.map { visible.contains($0) ? (order.next() ?? $0) : $0 }
            workspaces?[idx].toolIDs = next
        } else {
            let ranks = Dictionary(uniqueKeysWithValues:ids.enumerated().map { ($1,$0) })
            for i in items.indices { if let rank = ranks[items[i].id] { items[i].position = rank } }
        }
    }
}
