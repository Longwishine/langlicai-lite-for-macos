# macOS 版本分支

| 分支 | 内容 |
| --- | --- |
| `mac` | Android 沙盒运行时、投屏和增量更新外壳 |
| `mac-native` | SwiftUI、AppKit 和系统框架实现的独立原生应用 |

原有 `main` 保留沙盒项目历史。原生版使用独立应用标识和本地账本。原生更新资源使用 `native-v` 标签，沙盒发布流程沿用原有规则。

原生分支从仓库根目录执行 `swift test --build-system native -debug-info-format none -j 4 -Xswiftc -gnone` 和 `bash scripts/package.sh`。沙盒分支的构建步骤见其 README。
