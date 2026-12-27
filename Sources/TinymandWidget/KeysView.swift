import HubCore
import SwiftUI
import WidgetKit

struct KeysView: View {
    let shelf: Shelf
    @Environment(\.widgetFamily) private var family
    var body: some View { KeyGrid(shelf:shelf,small:family == .systemSmall) }
}
struct KeyGrid: View {
    let shelf: Shelf
    let small: Bool
    var body: some View {
        if shelf.keys.isEmpty {
            Text(shelf.hint).font(.system(size:12.5)).foregroundStyle(.white.opacity(0.65)).multilineTextAlignment(.center)
                .frame(maxWidth:.infinity,maxHeight:.infinity).widgetURL(Address.pad.url)
        } else {
            let across = small ? 2 : 3
            // A small widget is one single target, so it opens the pad. In a larger one each key leads to its tool.
            Grid(horizontalSpacing:small ? 10 : 8,verticalSpacing:small ? 10 : 8) {
                ForEach(0..<2,id:\.self) { row in
                    GridRow {
                        ForEach(0..<across,id:\.self) { column in
                            let place = row*across + column
                            if place < shelf.keys.count {
                                let key = shelf.keys[place]
                                Link(destination:Address.tool(key.id).url) { small ? AnyView(tile(key,34)) : AnyView(card(key)) }
                            } else { Color.clear }
                        }
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).widgetURL(Address.pad.url)
        }
    }
    private func tile(_ key: Shelf.Key, _ size: CGFloat) -> some View {
        Image(systemName:key.symbol).font(.system(size:size*0.48,weight:.medium)).foregroundStyle(.white.opacity(0.9))
            .frame(width:small ? nil : size,height:small ? nil : size).frame(maxWidth:small ? .infinity : nil,maxHeight:small ? .infinity : nil)
            .background(.white.opacity(0.10),in:RoundedRectangle(cornerRadius:small ? 16 : size/2,style:.continuous))
            .accessibilityLabel(key.title)
    }
    private func card(_ key: Shelf.Key) -> some View {
        VStack(alignment:.leading,spacing:5) {
            tile(key,24)
            Text(key.title).font(.system(size:11.5,weight:.medium)).foregroundStyle(.white.opacity(0.94)).lineLimit(1)
        }.padding(8).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading).background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:11,style:.continuous))
    }
}
