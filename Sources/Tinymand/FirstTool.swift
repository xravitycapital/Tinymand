import Foundation
import HubCore

/// A first task with no account and the same review and run boundaries as other tools.
@MainActor extension Store {
    static let exampleCode = #"""
    #!/bin/sh
    # Title: Tinymand Demo
    set -eu
    cd "$(dirname "$0")"
    lines=$(wc -l < Input/example.txt | tr -d ' ')
    name="example-$$.txt"
    set -C
    printf '%s\n' "$lines" > "$TINYMAND_RESULT_DIR/$name"
    set +C
    printf '%s\n' "$name" > "$TINYMAND_RESULT_FILE"
    """#
    var suggestedSpaceName:String {
        for n in 1...1000 {
            let name=String(L("新建空间").prefix(20))+" "+String(n)
            if data.workspaceNameError(name)==nil {return name}
        }
        return ""
    }
    func tryFirstTool()throws {
        guard maker.requestID==nil,!maker.sending else {throw Issue("请先等当前任务结束。")}
        let label=L("统计示例行数")
        let guide=L("示例有三行。试运行后，打开结果应看到 3。")
        let base=library.folder.appendingPathComponent("CreatedTools").standardizedFileURL.path+"/"
        if let old=data.items.first(where:{ t in
            MakerCandidate.eligible(t) && t.title==label && t.path.hasPrefix(base) &&
            (try? Script.read(t.path))?.source==Self.exampleCode
        }) {
            maker.select(old.id)
        } else {
            let example=AssistantTool(script:Self.exampleCode,guide:guide,samples:[.init(name:"example.txt",content:"A\nB\nC\n")])
            try example.save(in:library.folder) { path in
                let item=try MakerCandidate(path,in:data)
                guard !item.existing else {throw AssistantRequest.invalid}
                var next=try item.importing(into:data)
                guard let i=next.items.firstIndex(where:{$0.id==item.tool.id}) else {throw AssistantRequest.invalid}
                next.items[i].title=label
                guard commitSpaces(next) else {throw Issue("保存失败")}
                maker.select(item.tool.id)
                refreshFacts()
            }
        }
        maker.step = .test;maker.configuring=false;maker.message=guide
        navigate(.all);selected=maker.selected
    }
}
