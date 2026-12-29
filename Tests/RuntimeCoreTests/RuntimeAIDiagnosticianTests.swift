import XCTest
@testable import RuntimeCore

final class RuntimeAIDiagnosticianTests: XCTestCase {
    func testBuildPromptsIncludeArchitectureAndContext() {
        let context = RuntimeDiagnosticContext(
            lifecycleDescription: "异常",
            statusMessage: "sdkmanager 退出码 1",
            toolchain: .init(
                isArm64Host: true,
                hasHypervisorSupport: true,
                adbPath: "/opt/homebrew/bin/adb",
                emulatorPath: nil,
                scrcpyPath: "/opt/homebrew/bin/scrcpy",
                existingAVDs: []
            ),
            config: .default,
            recentLogs: [
                "[Setup] ==> 2. 检测 Runtime 工具链...",
                "[Setup] Unable to locate a Java Runtime."
            ],
            userQuestion: "为什么初始化卡住了？"
        )

        let systemPrompt = RuntimeAIDiagnostician.buildSystemPrompt()
        XCTAssertTrue(systemPrompt.contains("浪理财Lite"))
        XCTAssertTrue(systemPrompt.contains("sdkmanager"))
        XCTAssertTrue(systemPrompt.contains("10.0.2.2"))

        let userPrompt = RuntimeAIDiagnostician.buildUserPrompt(context: context)
        XCTAssertTrue(userPrompt.contains("Unable to locate a Java Runtime."))
        XCTAssertTrue(userPrompt.contains("为什么初始化卡住了？"))
        XCTAssertTrue(userPrompt.contains("emulator：未找到"))
    }

    func testMakeRequestBodyEncodesValidDeepSeekPayload() throws {
        let context = RuntimeDiagnosticContext(
            lifecycleDescription: "空闲",
            statusMessage: "等待启动沙箱",
            toolchain: .init(
                isArm64Host: true,
                hasHypervisorSupport: true,
                adbPath: nil,
                emulatorPath: nil,
                scrcpyPath: nil,
                existingAVDs: []
            ),
            config: .default,
            recentLogs: ["[Host] 启动"]
        )

        let data = try RuntimeAIDiagnostician.makeRequestBody(context: context)
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["model"] as? String, "deepseek-chat")
        XCTAssertEqual(json["stream"] as? Bool, false)
        let messages = try XCTUnwrap(json["messages"] as? [[String: String]])
        XCTAssertEqual(messages.count, 2)
        XCTAssertEqual(messages[0]["role"], "system")
        XCTAssertEqual(messages[1]["role"], "user")
    }

    func testParseResponseDecodesDeepSeekOutput() throws {
        let json = """
        {
          "id": "chatcmpl-123",
          "model": "deepseek-chat",
          "choices": [
            {
              "index": 0,
              "message": {
                "role": "assistant",
                "content": "**问题定位**：缺少 Java 运行时。\\n请执行 brew install openjdk@17。"
              }
            }
          ],
          "usage": {
            "prompt_tokens": 320,
            "completion_tokens": 45
          }
        }
        """
        let report = try RuntimeAIDiagnostician.parseResponse(data: Data(json.utf8))
        XCTAssertEqual(report.model, "deepseek-chat")
        XCTAssertTrue(report.summary.contains("缺少 Java 运行时"))
        XCTAssertEqual(report.promptTokens, 320)
        XCTAssertEqual(report.completionTokens, 45)
    }

    func testDiagnoseRejectsEmptyAPIKey() async {
        let context = RuntimeDiagnosticContext(
            lifecycleDescription: "空闲",
            statusMessage: "测试",
            toolchain: .init(
                isArm64Host: true,
                hasHypervisorSupport: true,
                adbPath: nil,
                emulatorPath: nil,
                scrcpyPath: nil,
                existingAVDs: []
            ),
            config: .default,
            recentLogs: []
        )

        do {
            _ = try await RuntimeAIDiagnostician.diagnose(apiKey: "   ", context: context)
            XCTFail("Expected missingAPIKey error")
        } catch let error as RuntimeAIDiagnosisError {
            XCTAssertEqual(error, .missingAPIKey)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
