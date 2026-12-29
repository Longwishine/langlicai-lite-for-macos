import AVFoundation
import LedgerCore
import SwiftUI

struct AdvisorView: View {
    let ledger: Ledger?
    let publicSymbols: [String]
    @AppStorage("advisor.turns.v1") private var stored = Data()
    @StateObject private var voice = VoiceInput()
    @State private var advisor = AdvisorClient()
    @State private var speaker = AVSpeechSynthesizer()
    @State private var question = ""
    @State private var operation: Task<Void, Never>?
    @State private var status: String?
    @State private var error: String?
    @State private var includesPortfolio = false
    @State private var showsSettings = false
    @State private var enteredKey = ""
    @State private var confirmsClear = false

    private var turns: [AdvisorTurn] {
        (try? JSONDecoder().decode([AdvisorTurn].self, from: stored)) ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("我的理财师").liteHeading()
                Spacer()
                Button("API 设置", systemImage: "key") { showsSettings = true }
                Button("清除对话", systemImage: "trash") { confirmsClear = true }
                    .disabled(turns.isEmpty || operation != nil)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(turns) { turn in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(turn.question).font(.headline)
                            Text(turn.answer).textSelection(.enabled)
                            ForEach(turn.sources) { source in
                                Link(source.title, destination: source.url).font(.caption)
                            }
                            Button("朗读", systemImage: "speaker.wave.2") { speak(turn.answer) }
                                .buttonStyle(.borderless)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .litePanel(12)
                        .id(turn.id)
                    }
                }
            }
            if let status { Label(status, systemImage: "clock").foregroundStyle(.secondary) }
            if let error { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red) }
            if let error = voice.error { Text(error).font(.caption).foregroundStyle(.secondary) }
            TextField("输入问题", text: $question, axis: .vertical).lineLimit(2...5)
            HStack {
                VoiceFieldButton(voice: voice, text: $question)
                Button("停止朗读", systemImage: "speaker.slash") { speaker.stopSpeaking(at: .immediate) }
                Toggle("本次附上持仓及现金", isOn: $includesPortfolio).disabled(ledger == nil)
                Spacer()
                if let operation {
                    Button("取消请求", role: .cancel) { operation.cancel() }
                } else {
                    Button("发送", systemImage: "paperplane") { send() }
                        .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || voice.active)
                }
            }
        }
        .padding(24)
        .onDisappear {
            operation?.cancel()
            voice.stop()
            speaker.stopSpeaking(at: .immediate)
        }
        .sheet(isPresented: $showsSettings, onDismiss: { enteredKey = "" }) {
            VStack(alignment: .leading, spacing: 14) {
                Text("DeepSeek API 设置").font(.headline)
                SecureField("API Key", text: $enteredKey)
                HStack {
                    Button("移除密钥", role: .destructive) {
                        do { try AdvisorCredential.remove(); showsSettings = false }
                        catch { self.error = error.localizedDescription }
                    }
                    Spacer()
                    Button("取消") { showsSettings = false }.keyboardShortcut(.cancelAction)
                    Button("保存") {
                        do {
                            try AdvisorCredential.save(enteredKey.trimmingCharacters(in: .whitespacesAndNewlines))
                            showsSettings = false
                        } catch { self.error = error.localizedDescription }
                    }.keyboardShortcut(.defaultAction).disabled(enteredKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.padding(24).frame(width: 460)
        }
        .confirmationDialog("清除本机对话历史？", isPresented: $confirmsClear) {
            Button("清除", role: .destructive) { stored = Data() }
        }
    }

    private func send() {
        let prompt = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, operation == nil else { return }
        guard let key = AdvisorCredential.load() else { showsSettings = true; return }
        let history = turns
        let context = includesPortfolio ? portfolioContext() : ""
        error = nil
        includesPortfolio = false
        operation = Task { @MainActor in
            defer { operation = nil; status = nil }
            do {
                let result = try await advisor.answer(key: key, question: prompt, publicSymbols: publicSymbols,
                                                      context: context, history: history) { message in
                    await MainActor.run { status = message }
                }
                try Task.checkCancellation()
                stored = try JSONEncoder().encode(Array((history + [result]).suffix(100)))
                if question.trimmingCharacters(in: .whitespacesAndNewlines) == prompt { question = "" }
            } catch is CancellationError { }
            catch { self.error = error.localizedDescription }
        }
    }

    private func portfolioContext() -> String {
        guard let ledger else { return "" }
        let cash = Currency.allCases.compactMap { currency in
            ledger.cash[currency].map { "现金 \(currency.rawValue) \($0)" }
        }
        let positions = ledger.positions.values.sorted { $0.symbol < $1.symbol }.map {
            "持仓 \($0.symbol) \($0.shares) 股，原币 \($0.currency.rawValue)"
        }
        return (cash + positions).joined(separator: "\n")
    }

    private func speak(_ answer: String) {
        speaker.stopSpeaking(at: .immediate)
        let clean = answer.replacingOccurrences(of: #"https?://\S+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[#*`|]"#, with: " ", options: .regularExpression)
        let utterance = AVSpeechUtterance(string: clean)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
        speaker.speak(utterance)
    }
}
