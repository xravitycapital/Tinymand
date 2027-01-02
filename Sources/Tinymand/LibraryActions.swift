import Foundation
import HubCore

/// A selection is bound to visible tool IDs. A change in query or workspace clears it.
struct ToolSelection {
    var editing=false
    var unused=false
    var ids=Set<UUID>()
    var anchor:UUID?
    mutating func reset(keepingMode:Bool=false) {
        ids.removeAll();anchor=nil;editing=keepingMode && editing
        if !editing {unused=false}
    }
    mutating func pick(_ id:UUID,ordered:[UUID],focus:UUID?,extend:Bool,add:Bool) {
        guard let end=ordered.firstIndex(of:id) else {return}
        if !editing,let focus,ordered.contains(focus) {ids=[focus];anchor=focus}
        editing=true
        if extend,let a=anchor,let start=ordered.firstIndex(of:a) {
            if !add {ids.removeAll()}
            ids.formUnion(ordered[min(start,end)...max(start,end)])
        } else {
            if ids.contains(id) {ids.remove(id)} else {ids.insert(id)}
            anchor=id
        }
        ids.formIntersection(ordered)
    }
}

struct RemovalPlan:Identifiable {
    enum Mode {case records, trash}
    struct Entry:Identifiable {
        let tool:Tool
        let blocked:String?
        let protectedFile:String?
        let stamps:[FileStamp]
        var id:UUID {tool.id}
        var mayTrash:Bool {blocked==nil && protectedFile==nil && !stamps.isEmpty}
    }
    let id=UUID()
    let entries:[Entry]
    let revision:UUID
    let space:UUID?
    var removable:[Entry] {entries.filter{$0.blocked==nil}}
    var recyclable:[Entry] {entries.filter(\.mayTrash)}
    var fileCount:Int {recyclable.reduce(0){$0+$1.stamps.count}}

    static func stamp(_ path:String)->FileStamp? {
        let url=URL(fileURLWithPath:path,isDirectory:false)
        guard path.hasPrefix("/"),!path.unicodeScalars.contains(where:{$0.properties.generalCategory == .control || (0x202A...0x202E).contains($0.value) || (0x2066...0x2069).contains($0.value)}),
              Script.extensions.contains(url.pathExtension.lowercased()),
              !path.contains("\n"),!path.contains("\r"),path==url.standardizedFileURL.path,
              url.resolvingSymlinksInPath().path==path,
              !url.pathComponents.contains(where:{$0.lowercased().hasSuffix(".app") || $0==".Trash" || $0==".Trashes"}),
              let meta=try? url.resourceValues(forKeys:[.volumeIsLocalKey,.isAliasFileKey,.isPackageKey,.isRegularFileKey]),
              meta.volumeIsLocal==true, meta.isAliasFile != true, meta.isPackage != true, meta.isRegularFile==true else {return nil}
        var info=stat()
        guard lstat(path,&info)==0,info.st_mode & S_IFMT==S_IFREG,info.st_nlink==1 else {return nil}
        return FileStamp(path)
    }

    init(items:[Tool],catalog:Catalog,revision:UUID,active:(Tool)->Bool,uncertain:(Tool)->Bool) {
        self.revision=revision; space=catalog.activeSpace
        let running=Set(items.filter(active).map(\.id))
        let flows=Set(items.filter{$0.isWorkflow && !running.contains($0.id)}.map(\.id))
        var uses=[UUID:String](),allUses=[UUID:String](),owners=[String:Int]()
        func key(_ path:String)->String {path.precomposedStringWithCanonicalMapping.lowercased()}
        for item in catalog.items {
            for step in item.action?.steps ?? [] {
                allUses[step]=item.title
                if !flows.contains(item.id) {uses[step]=item.title}
            }
            for path in item.files {owners[key(path),default:0]+=1}
            if let path=item.resultLocation?.path {owners[key(path),default:0]+=1}
        }
        entries=items.map { item in
            var block:String?,protect:String?,stamps=[FileStamp]()
            if running.contains(item.id) {block=L("正在运行")}
            else if let title=uses[item.id] {block=L("工作流正在引用此项")+" · "+title}
            if !item.isScript {protect=L("仅移除入口")}
            else if let title=allUses[item.id] {protect=L("工作流正在引用此项")+" · "+title}
            else if uncertain(item) {protect=L("状态未知")}
            else if block==nil {
                for path in item.files {
                    guard owners[key(path)]==1,let stamp=Self.stamp(path) else {
                        protect=L("文件缺失、共享或不可安全移动");break
                    }
                    stamps.append(stamp)
                }
            }
            return Entry(tool:item,blocked:block,protectedFile:protect,stamps:stamps)
        }
    }
}

/// One in-memory undo for library-only removal, never a backup import or a file overwrite.
struct RemovalReceipt {
    let before:Catalog
    let ids:Set<UUID>
    let generation:UUID
    func permits(_ now:Catalog,generation:UUID)->Bool {
        guard generation==self.generation,now.keepLogs==before.keepLogs,now.readChats==before.readChats,
              now.expandedLookup==before.expandedLookup, now.items.count+ids.count==before.items.count,
              now.history.map(\.id)==before.history.filter({!ids.contains($0.tool)}).map(\.id),
              now.items.map(\.id)==before.items.filter({!ids.contains($0.id)}).map(\.id),
              now.spaces.map(\.id)==before.spaces.map(\.id) else {return false}
        for (new,old) in zip(now.spaces,before.spaces) where new.toolIDs != old.toolIDs.filter({!ids.contains($0)}) {return false}
        let used=Set(now.items.flatMap(\.files))
        return !before.items.contains {ids.contains($0.id) && !used.isDisjoint(with:$0.files)}
    }
    func applying(to current:Catalog,generation:UUID)throws->Catalog {
        guard permits(current,generation:generation) else {throw Issue("列表已变化，请重新选择。")}
        var result=current
        let kept=Dictionary(uniqueKeysWithValues:current.items.map{($0.id,$0)})
        var restoredPaths=Set<String>()
        result.items=before.items.map { tool in
            if let kept=kept[tool.id] {return kept}
            var copy=tool
            restoredPaths.formUnion(tool.files)
            // Restore a local review only for the exact same target. Never restore process ownership.
            copy.stopIdentity=nil
            if !copy.isWorkflow && (copy.approved.isEmpty || (try? copy.validateTrust())==nil) {
                copy.approved=[:];copy.approvedSignals=nil;copy.allowPortCheck=nil
            }
            return copy
        }
        for index in result.items.indices where result.items[index].isWorkflow {
            let t=result.items[index]
            if t.action?.steps.contains(where:{ids.contains($0)})==true || ids.contains(t.id) {
                if (try? result.reviewToken(for:t)) != t.approved[t.path] {result.items[index].approved=[:]}
            }
        }
        for i in result.spaces.indices { result.workspaces?[i].toolIDs=before.spaces[i].toolIDs }
        result.ignored.removeAll {restoredPaths.contains($0) && !before.ignored.contains($0)}
        for id in ids {
            if let value=before.counts?[id.uuidString] {
                if result.counts==nil {result.counts=[:]}
                result.counts?[id.uuidString]=value
            }
        }
        let recent=Dictionary(current.history.map{($0.id,$0)},uniquingKeysWith:{a,_ in a})
        result.history=before.history.map{recent[$0.id] ?? $0}
        let pending=Set((before.arrivals ?? []).filter{ids.contains($0)})
        if !pending.isEmpty {result.arrivals=(before.arrivals ?? []).filter{pending.contains($0) || current.arrivals?.contains($0)==true}}
        try result.validateSpaces()
        return result
    }
}

@MainActor extension Store {
    var selectedTools:[Tool] { visible.filter {selection.ids.contains($0.id)} }
    func toggleUnused() {
        selection.reset(keepingMode:true)
        selection.editing=true
        selection.unused.toggle()
    }
    func selectAllVisible() {
        selection.editing=true;selection.ids=Set(visible.map(\.id));selection.anchor=visible.first?.id
    }
    func pickRow(_ id:UUID,extend:Bool=false,add:Bool=false) {
        if selection.editing || extend || add {
            selection.pick(id,ordered:visible.map(\.id),focus:current?.id,extend:extend,add:add)
        }
        selected=id
    }
    func setPinned(_ target:Bool) {
        let items=selectedTools.filter{!$0.isArchived && data.isPinned($0) != target}
        guard !items.isEmpty else {return}
        var next=data
        if target {next.pin(items.map(\.id))}
        else {
            for t in items {next.togglePinned(t.id)}
        }
        if commitSpaces(next) {selection.reset();refreshFacts();tell(L(target ? "加入常用":"移出常用")+" · "+String(items.count))}
    }
    func protectedInBatch(_ t:Tool)->Bool {
        active(t) || serviceWaits[t.id] != nil || observations[t.id]?.listening==true ||
        webOwners[t.id] != nil || stopChecks[t.id] != nil
    }
    func removalPlan(_ rows:[Tool])->RemovalPlan {
        RemovalPlan(items:rows,catalog:data,revision:libraryRevision,active:protectedInBatch,uncertain:{
            ($0.port != nil || $0.monitorConfig != nil) && ![.offline,.paused,.unloaded].contains(self.live($0))
        })
    }
    func requestRemoval(_ rows:[Tool]) {
        guard !rows.isEmpty,sheet==nil,!working,sweepTask==nil,!loadingKit,writable else {
            tell(L("请先等当前任务结束。"));return
        }
        let latest=rows.compactMap {currentRecord($0.id)}
        guard latest.count==rows.count,zip(latest,rows).allSatisfy({$0.files==$1.files}) else {
            tell(L("列表已变化，请重新选择。"));return
        }
        sheet = .removal(removalPlan(latest))
    }
    var canUndoRemoval:Bool {
        removalReceipt?.permits(data,generation:libraryRevision)==true
    }
    func undoRemoval() {
        guard let receipt=removalReceipt,canUndoRemoval,!working,!loadingKit,sheet==nil else {return}
        do {
            let restored=try receipt.applying(to:data,generation:libraryRevision)
            guard commitSpaces(restored) else {return}
            let first=data.items.first(where:{receipt.ids.contains($0.id)})
            removalReceipt=nil;selection.reset();navigate(first?.isArchived==true ? .shelf:.all)
            selected=first?.id
            tell(L("已恢复")+" · "+String(receipt.ids.count))
            memory.forget();refreshFacts();check()
        }catch {tell(L(error.localizedDescription))}
    }
}

extension RemovalPlan {
    struct Outcome {
        var removed=Set<UUID>()
        var failed=[String]()
        var moved=[(source:String,trash:URL)]()
        mutating func rollBack(from index:Int=0) {
            let fs=FileManager.default
            for pair in moved[index...].reversed() {
                do {try fs.moveItem(at:pair.trash,to:URL(fileURLWithPath:pair.source))}
                catch {failed.append(pair.source+" · "+L("请从废纸篓恢复"))}
            }
            moved.removeSubrange(index...)
        }
    }
    static func recycle(_ path:String)throws ->URL {
        var moved:NSURL?
        try FileManager.default.trashItem(at:URL(fileURLWithPath:path),resultingItemURL:&moved)
        guard let result=moved as URL? else {throw Issue("请从废纸篓恢复")}
        return result
    }
}

@MainActor extension Store {
    /// Never expand the original selection. Re-check identities and dependencies at commit time.
    @discardableResult
    func applyRemoval(_ plan:RemovalPlan,mode:RemovalPlan.Mode,
                      trash:(String)throws->URL = RemovalPlan.recycle,
                      persist:((Catalog)throws->Void)?=nil)throws -> RemovalPlan.Outcome {
        let conflict=Issue("列表已变化，请重新选择。")
        guard case .removal(let shown)=sheet,shown.id==plan.id,plan.revision==libraryRevision,
              plan.space==data.activeSpace,!working,sweepTask==nil,!loadingKit,writable else {throw conflict}
        let visibleIDs=Set(visible.map(\.id))
        let now=plan.entries.compactMap { currentRecord($0.id) }
        guard now.count==plan.entries.count,Set(now.map(\.id)).count==now.count,
              now.allSatisfy({visibleIDs.contains($0.id)}) else {throw conflict}
        let fresh=removalPlan(now)
        let expected=mode == .records ? plan.removable:plan.recyclable
        let actual=mode == .records ? fresh.removable:fresh.recyclable
        guard !expected.isEmpty,expected.map(\.id)==actual.map(\.id) else {throw conflict}
        for (before,after) in zip(expected,actual) {
            guard before.tool.id==after.id,before.tool.files==after.tool.files,before.tool.action==after.tool.action,
                  before.tool.title==after.tool.title, mode == .records || before.stamps==after.stamps else {throw conflict}
        }
        var outcome=RemovalPlan.Outcome()
        if mode == .records {
            outcome.removed=Set(actual.map(\.id))
        } else {
            for entry in actual {
                let start=outcome.moved.count
                do {
                    for (file,stamp) in zip(entry.tool.files,entry.stamps) {
                        guard RemovalPlan.stamp(file)==stamp else {throw conflict}
                        let location=try trash(file)
                        outcome.moved.append((file,location))
                    }
                    outcome.removed.insert(entry.id)
                } catch {
                    outcome.failed.append(entry.tool.title+" · "+error.localizedDescription)
                    outcome.rollBack(from:start)
                }
            }
        }
        guard !outcome.removed.isEmpty else {return outcome}
        let before=data
        var next=data
        next.remove(ids:outcome.removed)
        do {
            try next.validateSpaces()
            if let persist {try persist(next)} else {try library.save(next)}
        } catch {
            let errors=outcome.failed.count
            outcome.rollBack()
            if outcome.failed.count>errors {throw Issue("请从废纸篓恢复")}
            throw Issue("保存失败")
        }
        data=next
        libraryRevision=UUID()
        removalReceipt=mode == .records ? RemovalReceipt(before:before,ids:outcome.removed,generation:libraryRevision):nil
        for id in outcome.removed {
            resetWeb(id);observations[id]=nil;probed.remove(id);online.remove(id);changed.remove(id)
            if completedResult?.run.id==id {completedResult=nil}
            if trouble?.tool==id {trouble=nil}
            if maker.selected==id {maker.selected=nil;maker.preview=nil;maker.includeCode=false}
        }
        selection.reset()
        sheet=nil
        if case .group(let name)=scope,!categories.contains(name) {navigate(.all)}
        selected=current?.id
        if refreshEnabled {surface.publish(self);badge?(!data.arrived.isEmpty)}
        refreshFacts();check()
        return outcome
    }
    func finishRemoval(_ plan:RemovalPlan,_ mode:RemovalPlan.Mode) {
        do {
            let result=try applyRemoval(plan,mode:mode)
            sheet=nil
            let total=result.removed.count
            let status=L(mode == .records ? "已移除":"已移到废纸篓")+" · "+String(mode == .records ? total:result.moved.count)
            if !result.failed.isEmpty {
                alert(status,L("未完成")+" · "+String(result.failed.count)+"\n"+result.failed.prefix(6).joined(separator:"\n"))
            } else if mode == .trash {
                tell(status+" · "+L("请从废纸篓恢复"),seconds:9)
            }
        } catch {sheet=nil;tell(L(error.localizedDescription),seconds:9)}
    }
}
