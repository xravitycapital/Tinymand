import Foundation
import HubCore

let help = """
tinymand register FILE [--title NAME] [--category NAME] [--note TEXT]
                         [--stop FILE] [--port 1..65535] [--mode managed|terminal|form]
                         [--codex UUID | --claude UUID] [--chat-title TITLE]
                         [--kind script|application|document] [--launchd LABEL] [--health /health]
tinymand validate MANIFEST.json
tinymand enqueue MANIFEST.json
tinymand check-layout LAYOUT.json
tinymand check-kit FILE.tinymandkit
tinymand export-layout PATH.json
tinymand list
Queues local actions for review only. Never approves or executes scripts.
"""
func absolute(_ path: String) -> String {
    URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.path
}
do {
    let library = Library()
    let args = Array(CommandLine.arguments.dropFirst())
    switch args.first {
    case "register":
        guard args.count >= 2, args.count.isMultiple(of: 2) else { throw Issue(help) }
        var request = Registration(path: absolute(args[1]))
        var origin = Conversation()
        if let id = ProcessInfo.processInfo.environment["CODEX_THREAD_ID"], UUID(uuidString:id) != nil { origin.thread = id }
        for i in stride(from: 2, to: args.count, by: 2) {
            let value = args[i+1]
            switch args[i] {
            case "--kind":
                guard let kind = ActionKind(rawValue:value),kind != .workflow else { throw Issue(help) }
                request.kind = kind
            case "--health": request.monitor = Monitor(label:request.monitor?.label,httpPath:value)
            case "--launchd": request.monitor = Monitor(label:value,httpPath:request.monitor?.httpPath)
            case "--codex": origin.client = .codex; origin.thread = value
            case "--claude": origin.client = .claude; origin.thread = value
            case "--chat-title": origin.title = value
            case "--title": request.title = value
            case "--category": request.category = value
            case "--note": request.note = value
            case "--stop": request.stop = absolute(value)
            case "--port":
                guard let port = UInt16(value), port > 0 else { throw Issue("Invalid port") }
                request.port = port
            case "--mode":
                guard let mode = RunMode(rawValue: value) else { throw Issue("Invalid mode") }
                request.mode = mode
            default: throw Issue(help)
            }
        }
        if !origin.isEmpty { request.origin = origin }
        try library.enqueue(request)
        print("Queued for review: \(request.path)")
    case "validate","enqueue","check-layout","export-layout":
        guard args.count == 2 else { throw Issue(help) }
        let url = URL(fileURLWithPath:absolute(args[1]))
        switch args[0] {
        case "check-layout": print("Layout keys:",try Layout.read(url).keys.count)
        case "export-layout":
            guard !FileManager.default.fileExists(atPath:url.path) else { throw Issue("Output exists") }
            try Layout(library.load()).write(to:url)
            print("Layout exported. Check display names before sharing.")
        default:
            let manifest = try Manifest.read(url)
            if args[0] == "enqueue" { try library.enqueue(manifest) }
            print(args[0] == "enqueue" ? "Queued for review:" : "Valid entries:", manifest.entries.count)
        }
    case "check-kit":
        guard args.count == 2 else { throw Issue(help) }
        let kit = try ToolKit.read(URL(fileURLWithPath:absolute(args[1])))
        print("Tools:",kit.layout.keys.count,"Scripts:",kit.scripts.count,"Local bindings:",kit.needsFiles.count)
    case "list":
        for item in try library.load().items {
            print([item.category,item.title,item.path,item.stopPath ?? ""].joined(separator: "\t"))
        }
    case nil,"help","--help": print(help)
    default: throw Issue(help)
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
