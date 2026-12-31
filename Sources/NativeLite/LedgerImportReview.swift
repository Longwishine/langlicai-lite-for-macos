import SwiftUI

struct LedgerMergePlan {
    let additions:[Entry]
    let skipped:Int
    static func make(existing:[Entry],incoming:[Entry]) throws -> Self {
        guard !incoming.isEmpty, Set(existing.map(\.id)).count==existing.count,
              Set(incoming.map(\.id)).count==incoming.count else { throw LedgerError.format }
        let local=Dictionary(uniqueKeysWithValues:existing.map { ($0.id,$0) })
        var additions:[Entry]=[], skipped=0
        for entry in incoming {
            if let old=local[entry.id] {
                var normalized=entry
                normalized.date=old.date
                guard abs(entry.date.timeIntervalSince(old.date))<0.001, normalized==old else { throw LedgerError.format }
                skipped += 1
            } else { additions.append(entry) }
        }
        _ = try LedgerState.replay(existing+additions)
        return Self(additions:additions,skipped:skipped)
    }
}
struct LedgerImportReview {
    let base:[Entry]
    let plan:LedgerMergePlan
    init(base:[Entry],incoming:[Entry]) throws {
        self.base=base
        self.plan=try LedgerMergePlan.make(existing:base,incoming:incoming)
    }
}
struct LedgerImportPanel:View {
    let review:LedgerImportReview
    let cancel:()->Void
    let confirm:()->Void
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Capsule().fill(Ink.muted.opacity(0.65)).frame(width:36,height:4).frame(maxWidth:.infinity)
            Text(review.plan.additions.isEmpty ? "无需导入" : "合并流水")
                .font(.system(size:20,weight:.bold)).padding(.vertical,3)
            Text(review.plan.additions.isEmpty ? "\(review.plan.skipped) 条流水已存在。"
                 : "新增 \(review.plan.additions.count) 条 · 跳过 \(review.plan.skipped) 条")
                .font(.system(size:14)).foregroundStyle(Ink.muted)
            HStack(spacing:10) {
                if !review.plan.additions.isEmpty { button("取消",primary:false,run:cancel) }
                button(review.plan.additions.isEmpty ? "知道了" : "导入",primary:true,
                       run:review.plan.additions.isEmpty ? cancel : confirm)
            }.padding(.top,6)
        }.padding(.horizontal,18).padding(.top,12).padding(.bottom,16)
            .frame(maxWidth:.infinity,alignment:.leading)
    }
    private func button(_ title:String,primary:Bool,run:@escaping ()->Void) -> some View {
        Button(action:run) {
            Text(title).font(.system(size:15,weight:.bold))
                .foregroundStyle(primary ? Color(white:0.12) : Ink.text)
                .frame(maxWidth:.infinity,minHeight:47)
                .background(primary ? Color(white:0.92) : Ink.pill,in:RoundedRectangle(cornerRadius:16))
        }.buttonStyle(.plain)
    }
}
