import SwiftUI
import AVFoundation

@MainActor final class AdvisorReader:NSObject,ObservableObject,AVSpeechSynthesizerDelegate {
    @Published private(set) var active:UUID?
    private let engine=AVSpeechSynthesizer()
    private var current:AVSpeechUtterance?
    override init() { super.init(); engine.delegate=self }
    func toggle(_ message:AdvisorMessage) {
        if active==message.id { stop(); return }
        stop()
        let text=message.answer.replacingOccurrences(of:"https?://\\S+",with:"",options:.regularExpression)
            .replacingOccurrences(of:"[*#]",with:"",options:.regularExpression)
        guard !text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
        let utterance=AVSpeechUtterance(string:text)
        utterance.voice=AVSpeechSynthesisVoice(language:"zh-CN")
        current=utterance; active=message.id; engine.speak(utterance)
    }
    func stop() { current=nil; active=nil; engine.stopSpeaking(at:.immediate) }
    nonisolated func speechSynthesizer(_ synthesizer:AVSpeechSynthesizer,didFinish utterance:AVSpeechUtterance) {
        Task { @MainActor [weak self] in if self?.current === utterance { self?.current=nil; self?.active=nil } }
    }
    nonisolated func speechSynthesizer(_ synthesizer:AVSpeechSynthesizer,didCancel utterance:AVSpeechUtterance) {
        Task { @MainActor [weak self] in if self?.current === utterance { self?.current=nil; self?.active=nil } }
    }
}

struct AdvisorPage:View {
    @EnvironmentObject var store:PortfolioStore
    @Environment(\.windowDismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    var back:(()->Void)?=nil
    var availableHeight:CGFloat=480
    @StateObject private var voice=VoiceInput()
    @StateObject private var reader=AdvisorReader()
    @State private var draft=""
    @State private var key=""
    @State private var configuring=false
    @State private var settings=false
    @State private var confirmDelete=false
    @State private var confirmClear=false
    @State private var busy=false
    @State private var includeHoldings=false
    @State private var confirmSend=false
    @State private var error:String?
    @State private var messages:[AdvisorMessage]=[]
    @State private var request:Task<Void,Never>?
    private var file:URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("LangLiCaiLiteNative",isDirectory:true).appendingPathComponent("advisor.json")
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                if let back { Button(action:back) { Image(systemName:"chevron.left") }.buttonStyle(.plain) }
                Text("理财师").font(.system(size:25,weight:.bold))
                Spacer()
                Button("设置") { settings=true }.buttonStyle(.plain).foregroundStyle(Ink.muted)
                if back == nil { AndroidCloseButton { dismiss() } }
            }
            Text("提问可联网检索 · 调用可能计费").font(.caption).foregroundStyle(Ink.muted)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:12) {
                        if messages.isEmpty {
                            Text("问问理财师").font(.system(size:17,weight:.semibold)).foregroundStyle(Ink.muted).padding(.vertical,16)
                        }
                        ForEach(messages) { m in
                            VStack(alignment:.leading,spacing:10) {
                                Text(m.question).font(.system(size:16,weight:.bold)).textSelection(.enabled)
                                Text(m.answer).font(.system(size:14)).textSelection(.enabled)
                                Button { reader.toggle(m) } label: {
                                    Label(reader.active==m.id ? "停止朗读" : "朗读",systemImage:reader.active==m.id ? "stop.circle" : "speaker.wave.2")
                                        .font(.caption)
                                }.buttonStyle(.plain).foregroundStyle(Ink.muted)
                                ForEach(m.sources,id:\.self) { raw in
                                    if let url=URL(string:raw), url.scheme=="https", let host=url.host {
                                        Link(host,destination:url).font(.caption).foregroundStyle(Ink.muted)
                                    }
                                }
                            }.padding(16).frame(maxWidth:.infinity,alignment:.leading).surface(radius:18).id(m.id)
                        }
                    }
                }.onChange(of:messages.count) { _,_ in
                    if let last=messages.last { withAnimation { proxy.scrollTo(last.id,anchor:.bottom) } }
                }
            }
            Toggle("结合本机持仓",isOn:$includeHoldings).toggleStyle(AndroidLabeledToggleStyle()).font(.caption)
            HStack(alignment:.bottom,spacing:8) {
                TextField("输入问题",text:$draft,axis:.vertical).textFieldStyle(.roundedBorder).lineLimit(2...6).disabled(busy)
                Button { if voice.listening { voice.stop() } else { Task { await voice.start { draft=$0 } } } } label: {
                    Image(systemName:voice.listening ? "stop.circle.fill" : "mic")
                }.disabled(busy)
                Button(busy ? "停止生成" : "发送") {
                    if busy { request?.cancel(); return }
                    if includeHoldings { confirmSend=true } else { send() }
                }.disabled(!busy && draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
            if busy { ProgressView().controlSize(.small) }
            if let error=error ?? voice.error { Text(error).font(.caption).foregroundStyle(Ink.down) }
        }
        .padding(back == nil ? 22 : 0)
        .frame(maxWidth:.infinity,maxHeight:back == nil ? .infinity : max(250,availableHeight-106))
        .task {
            if let data=try? Data(contentsOf:file), let saved=try? JSONDecoder().decode([AdvisorMessage].self,from:data) { messages=saved }
        }
        .onDisappear { voice.stop(); reader.stop(); request?.cancel() }
        .onChange(of:scenePhase) { _,phase in if phase != .active { voice.stop(); reader.stop() } }
        .windowSheet(isPresented:$settings,width:380,height:WindowChoiceLayout.preferredHeight(actionCount:settingsActions.count)) {
            WindowChoiceContent(title:"理财师设置",actions:settingsActions)
        }
        .windowSheet(isPresented:$confirmDelete,width:400,height:220) {
            WindowNoticeContent(title:"删除本机 API Key？",message:"",actions:[
                ("取消",{ confirmDelete=false }),
                ("删除",{ confirmDelete=false; do { try KeyVault.delete() } catch { self.error=error.localizedDescription } })
            ])
        }
        .windowSheet(isPresented:$confirmClear,width:400,height:220) {
            WindowNoticeContent(title:"清空本机理财师对话？",message:"",actions:[
                ("取消",{ confirmClear=false }),
                ("清空",{ confirmClear=false; do { try persist([]); messages=[]; reader.stop() } catch { self.error=error.localizedDescription } })
            ])
        }
        .windowSheet(isPresented:$confirmSend,width:420,height:240) {
            WindowNoticeContent(title:"发送持仓分析？",message:"将向 DeepSeek 发送问题、持仓代码、数量、成本和近期对话。",actions:[
                ("取消",{ confirmSend=false }),("发送至 DeepSeek",{ confirmSend=false; send() })
            ])
        }
        .windowSheet(isPresented:$configuring,width:380,height:220) {
            VStack(alignment:.leading,spacing:14) {
                Text("DeepSeek API").font(.headline)
                SecureField("API Key",text:$key).textFieldStyle(.roundedBorder)
                HStack {
                    Button("取消") { configuring=false; key="" }
                    Button("保存到钥匙串") {
                        let clean=key.trimmingCharacters(in:.whitespacesAndNewlines)
                        guard !clean.isEmpty, clean.count<=512, !clean.contains(where:{$0.isWhitespace}) else {
                            error=AdvisorError.invalidKey.localizedDescription; return
                        }
                        do { try KeyVault.save(clean); key=""; configuring=false }
                        catch { self.error=error.localizedDescription; configuring=false }
                    }.disabled(key.isEmpty)
                }
            }.padding(22).frame(maxWidth:.infinity,maxHeight:.infinity)
        }
    }
    private var settingsActions:[(String,()->Void)] {
        var actions:[(String,()->Void)]=[(KeyVault.read()==nil ? "设置 API Key" : "更换 API Key",{ settings=false; configuring=true })]
        if KeyVault.read() != nil { actions.append(("删除 API Key",{ settings=false; confirmDelete=true })) }
        actions.append(("清空对话",{ settings=false; confirmClear=true }))
        actions.append(("取消",{ settings=false }))
        return actions
    }
    private func persist(_ values:[AdvisorMessage]) throws {
        try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(values).write(to:file,options:.atomic)
    }
    func send() {
        guard let key=KeyVault.read() else { configuring=true; return }
        let question=draft, include=includeHoldings
        let context=include ? store.state.holdings.map {"\($0.symbol) 数量 \(decimalText($0.shares)) 成本 \(money($0.cost,$0.currency))"}.joined(separator:"\n") : ""
        let history=messages.suffix(4).map {$0.question+"\n"+$0.answer}.joined(separator:"\n")
        busy=true; error=nil
        request=Task {
            do {
                let answer=try await AdvisorService.ask(question,key:key,privateContext:context,history:include ? history : "")
                try Task.checkCancellation()
                let next=Array((messages+[answer]).suffix(50))
                try persist(next); messages=next; draft=""
            } catch is CancellationError { error="已取消" }
            catch { self.error=error.localizedDescription }
            busy=false
        }
    }
}
