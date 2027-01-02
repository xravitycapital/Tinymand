import SwiftUI
import HubCore

struct BatchDetail:View {
    @EnvironmentObject var store:Store
    var body:some View {
        let rows=store.selectedTools
        VStack(alignment:.leading,spacing:13) {
            Label(L("已选 %@ 个",String(rows.count)),systemImage:"checkmark.circle.fill")
                .font(.title3.bold()).foregroundStyle(Color.sea)
            Text(L("点击整行选择，不会运行工具。")).font(.callout).foregroundStyle(Color.muted)
            Rule()
            if !rows.isEmpty {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:12) {
                        ForEach(rows) { row in
                            HStack {
                                VStack(alignment:.leading,spacing:4) {
                                    Text(verbatim:row.title).lineLimit(1)
                                    if store.protectedInBatch(row) {
                                        Text(L("正在运行")).font(.caption).foregroundStyle(Color.live)
                                    } else {
                                        Text(verbatim:row.isWorkflow ? L("工作流"):compactPath(row.path))
                                            .font(.caption).lineLimit(1).truncationMode(.middle).foregroundStyle(Color.muted)
                                    }
                                }
                                Spacer()
                                SmallButton(icon:"xmark.circle",name:L("取消选择")+" · "+row.title) {
                                    store.selection.ids.remove(row.id)
                                }
                            }
                        }
                    }
                }
            } else {Spacer()}
            Rule()
            Text(store.spaceName).font(.callout).foregroundStyle(Color.muted)
            HStack {
                Button {store.setPinned(true)} label:{
                    Label(L("加入常用"),systemImage:"star").frame(maxWidth:.infinity)
                }.disabled(!rows.contains{!$0.isArchived && !store.data.isPinned($0)})
                Button {store.setPinned(false)} label:{
                    Label(L("移出常用"),systemImage:"star.slash").frame(maxWidth:.infinity)
                }.disabled(!rows.contains{!$0.isArchived && store.data.isPinned($0)})
            }.buttonStyle(ActionStyle(primary:false))
            Button {store.requestRemoval(rows)} label:{
                Label(L("移除或删除…"),systemImage:"trash").frame(maxWidth:.infinity)
            }.buttonStyle(ActionStyle()).disabled(rows.isEmpty)
        }.padding(.horizontal,19).padding(.top,38).padding(.bottom,22)
    }
}

struct RemovalReview:View {
    @EnvironmentObject var store:Store
    let plan:RemovalPlan
    var body:some View {
        let available=plan.removable.count
        let files=plan.fileCount
        let skipped=plan.entries.count-available
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(L("移除或删除…").trimmingCharacters(in:CharacterSet(charactersIn:"…."))).font(.title2.bold())
                Spacer()
                Text(L("已选 %@ 个",String(plan.entries.count))).foregroundStyle(Color.muted)
            }
            Text(L("移除会清理所有空间里的按键。仅移除可撤销。")).font(.callout)
            if skipped>0 {
                Text(L("已跳过")+" · "+String(skipped)).foregroundStyle(Color.warn)
            }
            Rule()
            ScrollView {
                LazyVStack(alignment:.leading,spacing:12) {
                    ForEach(plan.entries) { entry in
                        VStack(alignment:.leading,spacing:3) {
                            HStack {
                                Text(verbatim:entry.tool.title).fontWeight(.semibold)
                                Spacer()
                                if let reason=entry.blocked {
                                    Text(verbatim:L("已跳过")+" · "+reason).font(.caption).foregroundStyle(Color.warn)
                                } else if let reason=entry.protectedFile {
                                    Text(verbatim:reason).font(.caption).foregroundStyle(Color.muted)
                                } else {
                                    Text(L("脚本")+" · "+String(entry.stamps.count)).font(.caption).foregroundStyle(Color.sea)
                                }
                            }
                            if !entry.tool.isWorkflow {
                                ForEach(Array(entry.tool.files.enumerated()),id:\.offset) { index,path in
                                    HStack(alignment:.firstTextBaseline,spacing:6) {
                                        if index>0 {Text(L("停止")).font(.caption).fixedSize()}
                                        Text(verbatim:compactPath(path))
                                            .font(.callout).textSelection(.enabled)
                                            .environment(\.layoutDirection,.leftToRight)
                                            .fixedSize(horizontal:false,vertical:true)
                                    }.foregroundStyle(Color.muted)
                                }
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                }.padding(.trailing,6)
            }.scrollIndicators(.visible).frame(maxHeight:210)
            Rule()
            if available>0 {
                Button {store.finishRemoval(plan,.records)} label:{
                    Label(L("仅从小令移除")+" · "+L("%@ 个工具",String(available)),systemImage:"minus.circle").frame(maxWidth:.infinity)
                }.buttonStyle(ActionStyle())
                Text(L("保留所有原文件。")).font(.callout).foregroundStyle(Color.muted)
            }
            if files>0 {
                Button(role:.destructive) {store.finishRemoval(plan,.trash)} label:{
                    Label(L("移到废纸篓")+" · "+L("%@ 个文件",String(files)),systemImage:"trash").foregroundStyle(Color.warn).frame(maxWidth:.infinity)
                }.buttonStyle(ActionStyle(primary:false))
                Text(L("只移走标为脚本的文件并移除对应工具。文件夹和结果不动。")).font(.callout)
                    .fixedSize(horizontal:false,vertical:true).foregroundStyle(Color.muted)
            }
            HStack {Spacer();Button(L("取消")) {store.sheet=nil}.keyboardShortcut(.cancelAction)}
        }.frame(width:485).padding(23)
    }
}

struct RemovalBanner:View {
    @EnvironmentObject var store:Store
    var body:some View {
        if let receipt=store.removalReceipt,store.canUndoRemoval {
            HStack(spacing:9) {
                Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.live)
                Text(L("已移除")+" · "+String(receipt.ids.count)).lineLimit(1)
                Spacer()
                Button(L("撤销移除")) {store.undoRemoval()}.buttonStyle(.plain).foregroundStyle(Color.sea)
                    .disabled(store.working || store.loadingKit)
                SmallButton(icon:"xmark",name:L("关闭窗口")){store.removalReceipt=nil}
            }.padding(.leading,11).padding(.trailing,4).frame(minHeight:37)
                .background(Color.quiet,in:RoundedRectangle(cornerRadius:9)).padding(.horizontal,18).padding(.bottom,9)
        }
    }
}
