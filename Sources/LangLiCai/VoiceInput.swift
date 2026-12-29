import AVFoundation
import Foundation
import LedgerCore
import Speech
import SwiftUI

@MainActor
final class VoiceInput: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var text = ""
    @Published private(set) var error: String?
    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var task: SFSpeechRecognitionTask?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var installedTap = false
    private var generation = UUID()

    func start() async {
        guard !active else { return }
        let current = UUID()
        generation = current
        active = true
        text = ""
        error = nil
        let microphone = await AVCaptureDevice.requestAccess(for: .audio)
        guard generation == current else { return }
        guard microphone else { stop("请在系统设置允许麦克风访问。"); return }
        let permission = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard generation == current else { return }
        guard permission == .authorized else { stop("请在系统设置允许语音识别。"); return }
        guard let recognizer, recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
            stop("当前设备的离线中文语音识别不可用。")
            return
        }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { stop("未找到可用麦克风。"); return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.contextualStrings = ["入金", "出金", "买入", "卖出", "股", "人民币", "港币", "美元"]
        self.request = request
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        installedTap = true
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            let transcript = result?.bestTranscription.formattedString
            let complete = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor [weak self] in
                guard let self, self.generation == current else { return }
                if let transcript { self.text = transcript }
                if failed || complete {
                    self.stop(failed && self.text.isEmpty ? "未能识别语音，请重试。" : nil)
                }
            }
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            stop("无法启动麦克风。")
        }
    }

    func stop(_ message: String? = nil) {
        generation = UUID()
        active = false
        if let message { error = message }
        engine.stop()
        if installedTap {
            engine.inputNode.removeTap(onBus: 0)
            installedTap = false
        }
        request?.endAudio()
        task?.cancel()
        task = nil
        request = nil
    }
}

struct VoiceFieldButton: View {
    @ObservedObject var voice: VoiceInput
    @Binding var text: String

    var body: some View {
        Button(voice.active ? "停止听写" : "语音输入", systemImage: voice.active ? "stop.circle" : "mic") {
            if voice.active {
                voice.stop()
                if !voice.text.isEmpty { text = voice.text }
            } else {
                Task { await voice.start() }
            }
        }
        .onChange(of: voice.text) {
            if !voice.text.isEmpty { text = voice.text }
        }
        .help(voice.error ?? "离线中文听写")
    }
}

struct VoiceLedgerDraftView: View {
    let onDraft: (Entry) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var voice = VoiceInput()
    @State private var transcript = ""
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("语音记账").font(.headline)
            Text("入金 1000 人民币 · 买入 AAPL 10 股 每股 150 美元")
                .font(.caption).foregroundStyle(.secondary)
            TextField("识别文字可编辑", text: $transcript, axis: .vertical).lineLimit(3...5)
            if let error = failure ?? voice.error {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            HStack {
                VoiceFieldButton(voice: voice, text: $transcript)
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("核对草稿") {
                    do { onDraft(try VoiceDraft.parse(transcript)); dismiss() }
                    catch { failure = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
                    .disabled(voice.active || transcript.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 500)
        .onDisappear { voice.stop() }
    }
}
