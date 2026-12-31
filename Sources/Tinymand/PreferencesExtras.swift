import SwiftUI
import UserNotifications
import HubCore

private final class PublicReleases:NSObject,VersionSource,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest, completionHandler:@escaping (URLRequest?) -> Void) { completionHandler(nil) }
    func latest() async throws -> ReleaseVersion {
        let url = URL(string:"https://api.github.com/repos/xravitycapital/Tinymand/releases/latest")!
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration:config,delegate:self,delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url:url)
        request.setValue("Tinymand",forHTTPHeaderField:"User-Agent")
        request.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")
        let (bytes,response) = try await session.bytes(for:request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,response.url == url else { throw Issue("未能读取 GitHub 正式版本。") }
        var body = Data()
        for try await b in bytes {
            guard body.count < 1048576 else { throw Issue("无法识别正式版本。") }
            body.append(b)
        }
        return try ReleaseVersion.published(body)
    }
}

struct ReleaseCheck:View {
    let source:any VersionSource = PublicReleases()
    @State private var busy = false
    @State private var message = ""
    @State private var newer:ReleaseVersion?
    private let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "1.5.0"
    var body:some View {
        Section {
            HStack {
                Text(L("小令") + " " + version)
                Spacer()
                Button(busy ? L("检查中…") : L("检查更新")) { check() }.disabled(busy)
            }
            if !message.isEmpty { Text(message).font(.callout) }
            if let newer { Link(L("在 GitHub 查看源码和说明"),destination:newer.source) }
        } header: { Text(L("版本更新")) } footer: {
            Text(L("仅点击时访问 GitHub 的小令正式发行页接口。GitHub 可见网络地址，不会收到工具或使用记录。不会自动下载安装。"))
                .font(.caption).foregroundStyle(Color.muted).fixedSize(horizontal:false,vertical:true)
        }
    }
    private func check() {
        busy = true; newer = nil; message = ""
        Task {
            defer { busy = false }
            do {
                let latest = try await source.latest()
                guard let local = ReleaseVersion(version) else { throw Issue("无法识别正式版本。") }
                if latest > local { newer = latest; message = L("发现新版本 %@",latest.string) }
                else { message = L("暂无更新。GitHub 正式版为 %@。",latest.string) }
            } catch { message = L("检查失败。请检查网络，稍后重试。") }
        }
    }
}

enum CompletionNotice {
    static func eligible(enabled:Bool, duration:TimeInterval, cancelled:Bool) -> Bool {
        enabled && duration >= 15 && !cancelled
    }
    static func message(failed:Bool) -> String {
        failed ? L("有一项任务未完成，请在小令中查看。") : L("有一项任务已完成。")
    }
}
extension Store {
    func trackNotification(_ tool:Tool) {
        guard data.completionAlerts == true,!tool.isService,!currentStep.values.contains(tool.id) else { return }
        notificationStarts[tool.id] = Date()
    }
    func notifyIfNeeded(_ record:HubCore.Record) {
        guard record.action == .start,record.result != "已交给终端",
              let start = notificationStarts.removeValue(forKey:record.tool),
              CompletionNotice.eligible(enabled:data.completionAlerts == true,duration:Date().timeIntervalSince(start),
                  cancelled:["终端状态未知","已取消"].contains(record.result) || record.output == L("已取消")),
              refreshEnabled, Bundle.main.bundleIdentifier == "xyz.xravity.taprow" else { return }
        let message = UNMutableNotificationContent()
        message.title = L("小令")
        message.body = CompletionNotice.message(failed:record.failed)
        let request = UNNotificationRequest(identifier:UUID().uuidString,content:message,trigger:nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }
}

struct CompletionPreference:View {
    @EnvironmentObject var store:Store
    @State private var asking = false
    @State private var denied = false
    var body: some View {
        Toggle(isOn:Binding(get:{ store.data.completionAlerts == true },set:change)) {
            Text(L("长任务完成时通知我"))
            Text(L("仅提醒运行至少 15 秒的任务成功或失败，不显示名称、路径或输出。"))
        }.disabled(asking)
        if denied { Text(L("通知权限未开启。可在系统设置的通知中允许小令发送提醒。")).font(.caption) }
    }
    private func change(_ enabled:Bool) {
        if !enabled { store.data.completionAlerts = false; store.notificationStarts = [:]; store.save(); return }
        asking = true
        Task {
            defer { asking = false }
            let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert])) == true
            denied = !allowed
            store.data.completionAlerts = allowed
            store.save()
        }
    }
}

extension Store {
    func notifyArrival(_ count:Int) {
        guard count > 0, data.arrivalAlerts == true, refreshEnabled,
              Bundle.main.bundleIdentifier == "xyz.xravity.taprow" else { return }
        let content = UNMutableNotificationContent()
        content.title = L("小令")
        content.body = L("新增 %@ 个工具",String(count))
        let request = UNNotificationRequest(identifier:"discoveries",content:content,trigger:nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }
}

struct ArrivalPreference:View {
    @EnvironmentObject var store:Store
    @State private var pending = false
    @State private var denied = false
    var body:some View {
        Toggle(L("通知新增数量"),isOn:Binding(get:{ store.data.arrivalAlerts == true },set:{ enabled in
            guard enabled else { store.data.arrivalAlerts = false; store.save(); return }
            let revision = store.libraryRevision
            pending = true
            Task {
                defer { pending = false }
                let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert])) == true
                guard revision == store.libraryRevision else { return }
                denied = !allowed; store.data.arrivalAlerts = allowed; store.save()
            }
        })).disabled(pending)
        if denied { Text(L("通知权限未开启。可在系统设置的通知中允许小令发送提醒。")).font(.caption) }
    }
}
