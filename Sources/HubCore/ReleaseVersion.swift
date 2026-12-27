import Foundation

public struct ReleaseVersion:Comparable,Sendable {
    private let numbers:[Int]
    public let string:String
    public init?(_ raw:String) {
        let name = raw.hasPrefix("v") ? String(raw.dropFirst()) : raw
        let parts = name.split(separator:".",omittingEmptySubsequences:false)
        guard parts.count == 3,parts.allSatisfy({ (1...8).contains($0.count) && $0.utf8.allSatisfy { (48...57).contains($0) } && ($0.count == 1 || $0.first != "0") }) else { return nil }
        numbers = parts.compactMap { Int($0) }
        string = name
    }
    public static func <(a:Self,b:Self) -> Bool { a.numbers.lexicographicallyPrecedes(b.numbers) }
    public static func published(_ bytes:Data) throws -> Self {
        struct Info:Decodable { let tag_name:String; let draft,prerelease:Bool }
        guard bytes.count <= 1048576,let info = try? JSONDecoder().decode(Info.self,from:bytes),
              !info.draft,!info.prerelease,let version = Self(info.tag_name) else { throw Issue("无法识别正式版本。") }
        return version
    }
    public var source:URL { URL(string:"https://github.com/xravitycapital/Tinymand/releases/tag/v"+string)! }
}

/// Boundaries for future clients. The default application uses manual actions and local storage.
public protocol WorkflowPlanner { func plan(for workflow:Tool) throws -> [Tool] }
extension Catalog:WorkflowPlanner {}
public protocol LocalSnapshot { func write(to url:URL) throws }
extension ManualBackup:LocalSnapshot {}
public protocol PortableDelivery { func write(to url:URL) throws }
extension ToolKit:PortableDelivery {}
extension Layout:PortableDelivery {}
public protocol ActivationSource { var requestedToolID:UUID { get } }
public protocol VersionSource:Sendable { func latest() async throws -> ReleaseVersion }
