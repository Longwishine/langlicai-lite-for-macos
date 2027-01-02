# 底栏材质与动画

## 方案

底栏只创建一层背景材质。macOS 26 优先使用 AppKit 的公开
`NSGlassEffectView`，通过运行时类和公开属性检测兼容旧 SDK。
系统缺少该类或必要属性时回退至 `NSVisualEffectView`。光泽胶囊由独立 AppKit 视图承载
Core Animation 渐变、边缘和弹簧动画。点击时从当前呈现位置移动，
拖动超过 5 pt 后跟随指针。拖动只在跨越标签时更新 SwiftUI 的选中态，
其余位置和形变直接更新保留的图层。窗口交互缩放期间隐藏模糊材质，
使用不透明底色，结束后恢复。支持减少动态效果和减少透明度。
底栏最大宽度按 Android 的 560 dp 换算为 525 pt，标签在整条底栏内
等宽分布，透镜两侧保留 4 dp。图标按 24 dp 换算。
按压时的径向光斑跟随指针，释放后淡出。光斑复用同一个渐变图层，
拖动期间不读取呈现图层。减少动态效果、减少透明度和缩放期间关闭光斑。
运行中开启减少动态效果或开始缩放时，已有弹簧立即归位。缩放期间同时关闭镜片阴影。
底栏阴影使用固定轮廓，缩放期间暂停绘制。
页面切换使用无动画事务，避免整页图表和列表参与弹簧合成。

Apple 在 macOS 26 提供 `GlassEffectContainer` 和
`NSGlassEffectContainerView`，可合并多个玻璃效果的渲染工作。
本机构建 SDK 和系统为 macOS 15，无法运行该系统液态玻璃 API。
系统玻璃路径已用模拟视图测试属性配置及回退，macOS 26 实机视觉和性能仍待验证。
底栏只有一个玻璃背景，当前无需创建合并多个玻璃视图的容器。
参考 [SwiftUI 文档](https://developer.apple.com/documentation/SwiftUI/Applying-Liquid-Glass-to-custom-views)、
[AppKit 玻璃视图文档](https://developer.apple.com/documentation/appkit/nsglasseffectview)、
[AppKit 容器文档](https://developer.apple.com/documentation/appkit/nsglasseffectcontainerview)及
[NSVisualEffectView 文档](https://developer.apple.com/documentation/appkit/nsvisualeffectview)。

## 验证范围

`DockNavigationLayoutTests` 覆盖宽度、命中边界、单一材质、
缩放降载和图层位置更新。测试中的离屏更新计时仅反映模型与图层属性提交开销，
不能作为 GPU 帧率或整页切换耗时。实机通过点击和跨标签拖动检查导航及光泽。
切换页面时仍会触发各页面自己的内容绘制和数据加载。

本机用 Instruments 的 Animation Hitches 模板录制过交互。该次导出的
目标进程汇总没有可用的卡顿记录，不能据此计算帧率或确认性能提升比例。
复测时应固定窗口尺寸和页面，分别记录点击、拖动、滚动与缩放，
并对照相同数据下的旧版本。原始 trace 可能包含本机环境信息，
留在本机，发布前先检查。

另一次 Time Profiler 采样包含四次跨标签拖动和其余空闲时间。应用栈中
最常出现的函数位于指数走势解析，底栏相关符号仅少量出现。采样不能覆盖
窗口服务器和 GPU 的全部工作，也不能据此推算帧率。指数解析现将开高低数组
各转换一次。可用 `swiftc -O scripts/benchmark-index-bridge.swift` 复现
数组转换的合成基准。一次本机测试中，3000 点的旧转换约 596 ms，
复用数组约 1.5 ms。该数字仅覆盖转换循环。
组合分钟曲线还将每个交易日的时段转换为日期区间，逐点判断直接比较时间。
测试逐分钟对照原有规则，覆盖美股提前收市和港股半日市。
市场指数交易状态圆点使用 Core Animation 透明度动画，行情过期、窗口失活
或启用减少动态效果时停止，避免逐帧刷新 SwiftUI 视图。
市场地图按指数变动重建地点与圆点路径，缩放和平移复用已生成的路径。
热力图详情仅定时刷新报价状态文字，图表不随该定时器重新构建。
热力图底部色标占据操作按钮和行情时间之间的剩余宽度，窄屏隐藏端点文字。
热力图操作图标按 Android 的矢量路径绘制，并保留按钮的无障碍名称。
详情订阅只发布当前标的的报价、周期、面积与持仓变化，其他标的更新会被合并过滤。

Instruments 的原始记录和导出目录可能包含进程环境变量及凭据，不应提交或分享。

v0.10.155 在 macOS 15 的回退路径下进行了一次 25 秒 Time Profiler 采样。
期间进行了多次跨标签拖动和页面切换。导出共 5735 条采样记录，
其中包含 `DockGlassView` 的栈有 2 条，包含 `DockNavigation` 的栈有 2 条。
采样含线程等待，不能由这些数量推断 GPU 开销或帧率。
后续性能对照需要固定操作序列并采集窗口服务器和渲染指标。

该次采样中，腾讯分钟数据处理和百度回退判断出现较频繁。
后续版本在解析时记录有效交易日，排序后直接按日期截取所需区间，
避免对每个数据点重复调用日历。回退判断同样按日区间比较时间戳。
测试覆盖乱序、重复交易日、未来报价及三种市场。
可用 `swiftc -O scripts/benchmark-minute-selection.swift` 复现选择阶段的合成基准。
本机 5 日共 1955 点、重复 20 次，旧分组约 215 ms，已知日期分组约 0.42 ms。
该基准仅比较已排序数据的选择步骤，不包含网络、JSON 解析和图表绘制。
