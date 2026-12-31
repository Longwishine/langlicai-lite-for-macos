import SwiftUI

struct WindowNoticeContent:View {
    let title:String
    let message:String
    let actions:[(String,()->Void)]
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4).frame(maxWidth:.infinity)
            Text(title).font(.system(size:20,weight:.bold)).foregroundStyle(Ink.text)
            ScrollView {
                Text(message).font(.system(size:14)).foregroundStyle(Ink.muted)
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
            HStack(spacing:10) {
                ForEach(actions.indices,id:\.self) { i in
                    Button(action:actions[i].1) {
                        Text(actions[i].0).font(.system(size:14,weight:.semibold))
                            .frame(maxWidth:.infinity,minHeight:42)
                            .foregroundStyle(i==actions.count-1 ? Ink.adaptive(0x14161a,0xffffff) : Ink.text)
                            .background(i==actions.count-1 ? Ink.adaptive(0xe8ecf2,0x1a1e24) : Ink.pill,
                                        in:RoundedRectangle(cornerRadius:13))
                    }.buttonStyle(.plain)
                }
            }
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}
