import Foundation
import CryptoKit

public enum ActionKind: String, Codable, Sendable, CaseIterable {
    case script, document, application, workflow
}
public struct ToolAction: Codable, Sendable, Equatable {
    public var version = 1
    public let kind: ActionKind
    public var steps: [UUID]
    public init(_ kind: ActionKind,steps: [UUID] = []) { self.kind = kind; self.steps = steps }
}
public extension Tool {
    var kind: ActionKind { action?.kind ?? .script }
    var isScript: Bool { kind == .script }
    var isWorkflow: Bool { kind == .workflow }
    var canBeStep: Bool {
        !isArchived && !isWorkflow && (!isScript || (mode == .managed &&
            (!isService || (port ?? 0) > 0 || monitorConfig?.label != nil)))
    }
    static func workflow(_ title: String, steps: [UUID], category: String) -> Tool {
        var t = Tool(path:"",title:title,category:category)
        t.path = "workflow:" + t.id.uuidString
        t.action = ToolAction(.workflow,steps:steps)
        t.keySymbol = "square.stack.3d.up"
        return t
    }
    static func openTarget(_ path: String, kind: ActionKind) throws -> Tool {
        guard kind == .document || kind == .application else { throw Issue("Unsupported target") }
        var tool = Tool(path:path,category:kind == .application ? "应用" : "文档")
        tool.action = ToolAction(kind)
        tool.keySymbol = kind == .application ? "macwindow" : "doc.text"
        _ = try tool.fingerprint()
        return tool
    }
    func fingerprint() throws -> String {
        guard action?.version == 1, kind == .document || kind == .application,
              path.hasPrefix("/"), !path.contains("\n"), path == URL(fileURLWithPath:path).standardizedFileURL.path else {
            throw Issue("Invalid local target")
        }
        let url = URL(fileURLWithPath:path), fm = FileManager.default
        let attr = try fm.attributesOfItem(atPath:path)
        var marker = [path,kind.rawValue]
        if kind == .application {
            guard attr[.type] as? FileAttributeType == .typeDirectory, url.pathExtension.lowercased() == "app",
                  let bundle = Bundle(url:url), let binary = bundle.executableURL,
                  fm.isExecutableFile(atPath:binary.path) else { throw Issue("Select a macOS application") }
            marker += [binary.path, bundle.bundleIdentifier ?? "", bundle.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? ""]
            let info = try fm.attributesOfItem(atPath:binary.path)
            marker.append(String(describing:info[.modificationDate]))
            marker.append(String(describing:info[.size]))
        } else {
            let denied = Script.extensions + ["app","scpt","pkg","dmg","workflow","tool","webloc","inetloc","url","action","terminal","itermcolors","command","scptd","kext","plugin","prefpane","mobileconfig"]
            let meta = try url.resourceValues(forKeys:[.isAliasFileKey,.isPackageKey])
            guard !denied.contains(url.pathExtension.lowercased()), meta.isAliasFile != true,
                  meta.isPackage != true, attr[.type] as? FileAttributeType == .typeDirectory ||
                    (attr[.type] as? FileAttributeType == .typeRegular && !fm.isExecutableFile(atPath:path)) else {
                throw Issue("Choose a document or folder, not a script or executable")
            }
        }
        marker += [String(describing:attr[.systemNumber]),String(describing:attr[.systemFileNumber])]
        return SHA256.hash(data:try JSONEncoder().encode(marker)).map { String(format:"%02x",$0) }.joined()
    }
    func validateTrust() throws {
        if isScript { _ = try Script.verified(self) }
        else if !isWorkflow {
            guard try approved[path] == fingerprint() else { throw Issue("Target changed. Review again.") }
        } else { throw Issue("A workflow requires its catalog") }
    }
}
public extension Catalog {
    func plan(for workflow: Tool) throws -> [Tool] {
        guard let action = workflow.action, action.version == 1, action.kind == .workflow,
              (1...20).contains(action.steps.count), Set(action.steps).count == action.steps.count else {
            throw Issue("Choose 1–20 different steps")
        }
        return try action.steps.map { id in
            guard let t = items.first(where:{ $0.id == id }),t.canBeStep, t.id != workflow.id else {
                throw Issue("A step is missing or incompatible. Edit the workflow.")
            }
            return t
        }
    }
    func reviewToken(for tool: Tool) throws -> String {
        if !tool.isWorkflow { return try tool.fingerprint() }
        let steps = try plan(for:tool)
        var components = [tool.path]
        for step in steps {
            do { try step.validateTrust() }
            catch { throw Issue("Review first · " + step.title) }
            if step.isService {
                components += ["service-v1",String(step.port ?? 0),step.monitorConfig?.httpPath ?? "",step.monitorConfig?.label ?? "",
                    step.stopPath ?? "",step.stopPath.flatMap { step.approved[$0] } ?? "",step.pagePath ?? ""]
            }
            if step.reportsResult == true { components += ["reported",step.resultLocation?.path ?? ""] }
            components += [step.id.uuidString,step.kind.rawValue,step.path,step.approved[step.path] ?? ""]
        }
        return SHA256.hash(data:try JSONEncoder().encode(components)).map { String(format:"%02x",$0) }.joined()
    }
}
