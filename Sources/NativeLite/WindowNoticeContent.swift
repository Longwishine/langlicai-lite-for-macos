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
                    AndroidActionButton(title:actions[i].0,
                        style:i==actions.count-1 ? .primary : .secondary,action:actions[i].1)
                }
            }
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
    }
}
