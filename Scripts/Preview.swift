import SwiftUI
import HubCore

/// Renders the real views with synthetic data. Uses a temporary library and its own
/// preference domain, with refresh disabled, so it never reads or writes the user's tools.
@main struct Preview {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let out = URL(fileURLWithPath:CommandLine.arguments[1]), lang = LocaleSettings.code
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Tinymand-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:root) }
        func save<V:View>(_ name:String,_ store:Store,_ size:CGSize? = nil,@ViewBuilder _ view:() -> V) {
            let host = NSHostingView(rootView:view().environmentObject(store).foregroundStyle(Color.ink).tint(.sea).background(Color.canvas).preferredColorScheme(.dark))
            let window = NSWindow(contentRect:NSRect(origin:NSPoint(x:-6000,y:-6000),size:size ?? CGSize(width:500,height:500)),styleMask:.borderless,backing:.buffered,defer:false)
            window.appearance = NSAppearance(named:.darkAqua)
            window.contentView = host
            window.setContentSize(size ?? host.fittingSize)
            window.orderBack(nil)
            RunLoop.main.run(until:Date().addingTimeInterval(0.35))
            if size == nil { window.setContentSize(host.fittingSize) }
            host.layoutSubtreeIfNeeded()
            let b = host.bounds
            let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(b.width*2),pixelsHigh:Int(b.height*2),bitsPerSample:8,samplesPerPixel:4,
                                       hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            rep.size = b.size
            host.cacheDisplay(in:b,to:rep)
            try! rep.representation(using:.png,properties:[:])!.write(to:out.appendingPathComponent(name + "-" + lang + ".png"))
            window.orderOut(nil)
        }
        let demo = Demo(root)
        let ready = demo.store()
        let spaceName = lang == "en" ? "Writing" : "创作空间"
        let activeKeys = ready.data.pinned.map(\.id)
        try! ready.data.updateSpace(id:nil,name:lang == "en" ? "Teaching" : "教学",members:[activeKeys[4],activeKeys[2]])
        try! ready.data.updateSpace(id:nil,name:spaceName,members:activeKeys)
        save("Pad",ready) { Remote() }
        // The 1.1 examples use the real pad views and an isolated output file.
        let firstLaunch = Store(library:Library(folder:root.appendingPathComponent("first-launch")),refreshEnabled:false)
        firstLaunch.data.needsWelcome = true
        save("Onboarding",firstLaunch) { Remote() }
        save("Maintenance",ready) { MaintenanceView() }
        let approval = demo.store()
        var suggestion = approval.data.items[0]
        suggestion.approved = [:]
        suggestion.pagePath = "/desk"
        suggestion.monitorConfig = Monitor(httpPath:"/health")
        suggestion.suggestedSpace = spaceName
        approval.data.items[0] = suggestion
        save("AssistantSetup",approval) { FirstUse(item:suggestion,files:try! suggestion.files.map(Script.read)) }
        let orderDemo = demo.store()
        for i in orderDemo.data.items.indices { orderDemo.data.items[i].favorite = true }
        save("Reorder",orderDemo) { Remote(editing:true) }
        let personal = demo.store()
        personal.data = ready.data
        personal.online.removeAll()
        personal.data.items[0].pagePath = "/"
        personal.observations[activeKeys[0]] = Observation(listening:false)
        let output = root.appendingPathComponent(lang == "en" ? "Weekly report.pdf" : "本周报表.pdf")
        personal.data.items[2].resultLocation = ResultLocation(path:output.path,kind:.file)
        personal.data.items[1].title = lang == "en" ? "Publish notes" : "发布笔记"
        personal.data.items[2].title = lang == "en" ? "Weekly report" : "本周报表"
        personal.data.history = []
        let run = personal.beginResult(personal.data.items[2])
        try! Data("Example".utf8).write(to:output)
        let evidence = personal.finishResult(run,success:true)
        var success = HubCore.Record(tool:personal.data.items[2],action:.start,result:"执行成功")
        success.runFile = evidence
        var previous = HubCore.Record(tool:personal.data.items[1],action:.start,result:"退出码 1",failed:true)
        previous.date = Date().addingTimeInterval(-86400)
        personal.data.history = [success,previous]
        save("RunHistory",personal) { History() }
        save("PadResult",personal) { Remote() }
        personal.completedResult = nil
        // Display-only state. This preview process supplies its own identity, with no network or service.
        personal.webOwners[activeKeys[0]] = ProcessWitness(getpid())
        personal.online.insert(activeKeys[0])
        personal.observations[activeKeys[0]] = Observation(listening:true)
        save("PadReady",personal) { Remote() }
        let missing = personal.data.items[2]
        let moved = root.appendingPathComponent("Demo/Notes/Weekly.command")
        try! FileManager.default.moveItem(atPath:missing.path,toPath:moved.path)
        personal.facts = ToolFacts.collect(personal.data.items)
        personal.from(.pad) { personal.diagnose(missing) }
        save("PadDiagnosis",personal) { Remote() }
        let repair = try! ScriptRepair(missing,start:moved.path,stop:nil,in:personal.data)
        save("PadRepair",personal) {
            FirstUse(item:repair.candidate,files:repair.scripts,repair:repair).environment(\.padWidth,Remote.width)
        }
        try! FileManager.default.moveItem(atPath:moved.path,toPath:missing.path)
        let longName = demo.store(); longName.data = ready.data
        try! longName.data.updateSpace(id:nil,name:lang == "en" ? "Writing and publishing desk" : "课程设计与教学工具箱",members:activeKeys)
        save("PadLong",longName) { Remote() }
        let favorites = demo.store()
        favorites.data = ready.data
        favorites.navigate(.stars)
        save("Favorites",favorites,CGSize(width:975,height:630)) { Home() }
        save("Spaces",ready) { SpaceEditor(original:ready.data.currentSpace) }
        save("ExportKit",ready) { ExportKit(single:nil) }
        let kit = try! ToolKit(catalog:ready.data,selection:[activeKeys[0],activeKeys[2]],name:spaceName,
            about:lang == "en" ? "A local dashboard and file sync. Check paths before use." : "本地工作台与资料同步。使用前请核对项目位置。",include:[activeKeys[0]])
        save("ImportKit",ready) { ImportKit(kit:kit) }
        let review = demo.store()
        let steps = review.data.items.filter { $0.canBeStep }.prefix(2)
        let workflow = Tool.workflow(lang == "en" ? "Prepare a report" : "准备周报",steps:steps.map(\.id),category:spaceName)
        review.data.items.append(workflow)
        for i in review.data.items.indices where steps.contains(where:{ $0.id == review.data.items[i].id }) { review.data.items[i].approved = [:] }
        save("ReviewSteps",review) { TargetReview(item:workflow) }
        save("PadAll",ready) { Remote(browsing:true) }
        save("PadSearch",ready) { Remote(query:LocaleSettings.code == "en" ? "re" : "资料") }
        let paged = demo.store(); for i in paged.data.items.indices { paged.data.items[i].favorite = i != 0; paged.data.items[i].position = i }
        save("PadPages",paged) { Remote() }
        save("PadEdit",ready) { Remote(editing:true) }
        let shelf = Shelf(keys:ready.data.pinned.prefix(6).map(Shelf.Key.init),hint:"")
        save("Widget",ready,CGSize(width:344,height:164)) { KeyGrid(shelf:shelf,small:false).padding(14) }
        save("WidgetSmall",ready,CGSize(width:164,height:164)) { KeyGrid(shelf:shelf,small:true).padding(16) }
        save("PadAsk",ready) { Remote(query:LocaleSettings.code == "en" ? "the one Codex made for my report" : "Codex 做的那个整理报告的") }
        let fresh = demo.store()
        let visitor = fresh.data.items.firstIndex { $0.path.hasSuffix("page.command") }!
        fresh.data.items[visitor].learn(Background(source:"Claude",thread:UUID().uuidString,title:LocaleSettings.code == "en" ? "Start page" : "做一个导航页",date:Date(),evidence:.created),about:fresh.data.items[visitor].path)
        fresh.data.items[visitor].category = "开发工具"; fresh.data.items[visitor].keyColor = nil; fresh.data.items[visitor].keySymbol = nil
        fresh.data.arrivals = [fresh.data.items.last!.id,fresh.data.items[visitor].id]
        save("PadNews",fresh) { Remote() }
        save("LibraryNews",fresh,CGSize(width:1130,height:730)) { Home() }
        let broken = demo.store(); broken.trouble = broken.data.history[0]
        save("PadTrouble",broken) { Remote() }
        broken.data.history[0].output = "rsync: /Volumes/Backup: No such file or directory\nAPI_KEY=abc123"
        broken.from(.pad) { broken.askForHelp(broken.data.history[0]) }
        save("PadFix",broken) { Remote() }
        let sought = demo.store(); sought.spot = sought.data.items[2].id
        save("PadSpot",sought) { Remote() }
        save("Library",ready,CGSize(width:1130,height:730)) { Home() }
        let unknown = demo.store(tracer:Tracer(records:[DemoRecords(name:"Codex"),DemoRecords(name:"Claude")])); unknown.data.readChats = nil; unknown.selected = unknown.data.items.first { $0.path.hasSuffix("page.command") }!.id
        save("Unknown",unknown,CGSize(width:1130,height:730)) { Home() }
        let small = demo.store(); small.navigate(.recent)
        save("LibrarySmall",small,CGSize(width:975,height:630)) { Home() }
        let modes = demo.store(); modes.navigate(.modes)
        save("Modes",modes,CGSize(width:1130,height:730)) { Home() }
        let empty = demo.store(pinned:false)
        save("PadUnset",empty) { Remote() }
        let blank = Store(library:Library(folder:root.appendingPathComponent("blank")),refreshEnabled:false)
        save("PadBlank",blank) { Remote() }
        blank.discovery = DiscoveryStatus(directories:14128,discovered:8)
        save("Welcome",blank) { Remote() }
        ready.discovery = DiscoveryStatus(running:false,directories:20410,discovered:8,added:8,placed:6)
        save("Found",ready) { Remote() }
        ready.discovery = nil
        let report = ready.data.items.first { $0.path.hasSuffix("report.command") }!
        save("FirstUse",ready) { FirstUse(item:report,files:try! report.files.map(Script.read)) }
        let asking = demo.store(); asking.from(.pad) { asking.remoteAction(report) }
        save("PadConfirm",asking) { Remote() }
        let styling = demo.store(); styling.from(.pad) { styling.present(.key(report)) }
        save("PadKey",styling) { Remote() }
        let naming2 = demo.store(); let form = naming2.data.items.first { $0.mode == .form }!; naming2.from(.pad) { naming2.perform(form) }
        save("PadInput",naming2) { Remote() }
        var checked = report
        checked.approved = Dictionary(uniqueKeysWithValues:report.files.map { ($0,try! Script.read($0).digest) })
        ready.data.items[ready.data.items.firstIndex { $0.id == report.id }!] = checked
        save("Ready",ready) { FirstUse(item:report,files:[],done:true) }
        save("Target",ready) { TargetReview(item:ready.data.items.first { !$0.isScript && !$0.isWorkflow }!) }
        save("Edit",ready) { EditTool(item:report) }
        save("Settings",ready,CGSize(width:500,height:610)) { Preferences() }
        let naming = ready.data.items.first { $0.path.hasSuffix("new-project.command") }!
        if let spec = naming.inputPrompt(try! naming.files.map(Script.read)) { save("Input",ready) { InputSheet(item:naming,spec:spec) } }
    }
}

/// Only announces that records exist. It never reads any.
struct DemoRecords: ChatRecords {
    let name:String
    let isPresent = true
    func traces(_ subjects:[Subject],stop:@Sendable () -> Bool) -> [String:[Trace]] { [:] }
}
@MainActor struct Demo {
    let root:URL
    init(_ root:URL) { self.root = root }
    private func script(_ name:String,_ body:String) -> String {
        let url = root.appendingPathComponent("Demo/" + name)
        try! FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try! Data(body.utf8).write(to:url)
        try! FileManager.default.setAttributes([.posixPermissions:0o755],ofItemAtPath:url.path)
        return url.path
    }
    func store(pinned:Bool = true,tracer:Tracer? = nil) -> Store {
        let en = LocaleSettings.code == "en"
        func t(_ zh:String,_ english:String) -> String { en ? english : zh }
        let store = Store(library:Library(folder:root.appendingPathComponent(UUID().uuidString)),refreshEnabled:false,tracer:tracer)
        var items = [Tool]()
        func add(_ path:String,_ title:String,_ note:String,_ group:String,_ symbol:String?,_ color:Int?,mode:RunMode = .terminal,stop:String? = nil,port:UInt16? = nil,trusted:Bool = true) {
            var x = Tool(path:path,title:title,category:group,note:note,stopPath:stop,port:port,mode:mode)
            x.keySymbol = symbol; x.keyColor = color; x.favorite = pinned && items.count < 6; x.position = items.count
            if trusted { x.approved = Dictionary(uniqueKeysWithValues:x.files.map { ($0,try! Script.read($0).digest) }) }
            items.append(x)
        }
        add(script("workbench/start.command","#!/bin/bash\npython3 -m http.server 8123\n"),t("本地工作台","Workbench"),t("在浏览器里打开自己的工作台","Opens your workbench in the browser"),"开发工具",nil,nil,mode:.managed,stop:script("workbench/stop.command","#!/bin/bash\necho stop\n"),port:8123)
        add(script("report/report.command","#!/bin/bash\n# Weekly report\ncd \"$(dirname \"$0\")\"\nrm -f draft.txt\nopen report.html\n"),t("本周周报","Weekly report"),t("整理本周记录，生成周报网页","Turns this week’s notes into a page"),"内容生产",nil,nil,trusted:false)
        add(script("sync/sync.command","#!/bin/bash\necho sync\n"),t("资料同步","Sync files"),t("把资料复制到移动硬盘","Copies files to the external drive"),"系统维护",nil,nil,mode:.managed)
        add(script("model/start.command","#!/bin/bash\necho up\n"),t("语言模型","Local model"),t("在本机运行的 AI 助手","An assistant that runs on this Mac"),"AI 服务",nil,nil,mode:.managed,stop:script("model/stop.command","#!/bin/bash\necho down\n"))
        let doc = root.appendingPathComponent("Demo/Notes"); try! FileManager.default.createDirectory(at:doc,withIntermediateDirectories:true)
        var folder = try! Tool.openTarget(doc.standardizedFileURL.path,kind:.document)
        folder.title = t("课程资料","Course notes"); folder.note = t("打开这学期的课件文件夹","Opens this term’s folder"); folder.category = "教学工具"
        folder.favorite = pinned; folder.position = 4
        folder.approved = [folder.path:try! folder.fingerprint()]
        items.append(folder)
        func learn(_ i:Int,_ source:String,_ title:String,_ ask:String,_ told:String,_ days:Double,_ evidence:Background.Evidence) {
            items[i].learn(Background(source:source,thread:UUID().uuidString,title:title,ask:ask,told:told,date:Date().addingTimeInterval(-days*86400),evidence:evidence),about:items[i].path)
        }
        learn(1,"Codex",t("每周复盘自动化","Weekly review automation"),t("每周五都要手动整理一遍，能不能点一下就出周报？","I tidy my notes by hand every Friday. Can one click make the report?"),
              t("双击它会整理本周记录，生成周报网页并打开。不会发送给任何人。","Double-click it to turn this week’s notes into a page and open it. Nothing is sent."),12,.created)
        learn(2,"Claude",t("移动硬盘备份","External drive backup"),t("怎么把资料定期拷到硬盘？","How do I copy my files to the drive?"),t("插上硬盘后运行它，只复制有变化的文件。","Plug in the drive and run it. Only changed files are copied."),30,.mentioned)
        add(script("desk/new-project.command","#!/bin/bash\nread -r -p \"\(en ? "Project name:" : "项目名称：")\" PROJECT_NAME\nmkdir -p \"$PROJECT_NAME\"\n"),t("新建项目","New project"),t("填个名称，自动建好文件夹","Creates a project folder from a name"),"科研工具",nil,nil,mode:.form)
        add(script("desk/page.command","#!/bin/bash\nopen page.html\n"),t("导航页","Start page"),t("打开常用网址","Opens your usual sites"),"内容生产",nil,nil,trusted:false)
        add(script("desk/chat.command","#!/bin/bash\nclaude\n"),t("对话助手","Chat"),"","AI 服务",nil,nil,trusted:false)
        store.data.items = items; store.data.readChats = true
        store.data.counts = [:]
        for (i,x) in items.enumerated() { for _ in 0..<(7-min(i,6)) { store.data.markUsed(x,.start,at:Date().addingTimeInterval(-Double(i)*86400)) } }
        store.data.history = [HubCore.Record(tool:items[2],action:.start,result:"退出码 1",output:"Drive not found",failed:true)]
        store.facts = ToolFacts.collect(items)
        store.probed = [items[0].id]; store.online = [items[0].id]
        store.selected = items[1].id
        return store
    }
}
