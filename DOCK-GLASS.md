# 底栏材质与动画

## 方案

在 macOS 15.6.1、Xcode 16.4 的构建环境中，底栏使用一个
`NSVisualEffectView` 提供窗口内材质。光泽胶囊由独立 AppKit 视图承载
Core Animation 渐变、边缘和弹簧动画。点击时从当前呈现位置移动，
拖动超过 5 pt 后跟随指针。拖动只在跨越标签时更新 SwiftUI 的选中态，
其余位置和形变直接更新保留的图层。窗口交互缩放期间隐藏模糊材质，
使用不透明底色，结束后恢复。支持减少动态效果和减少透明度。
按压时的径向光斑跟随指针，释放后淡出。光斑复用同一个渐变图层，
拖动期间不读取呈现图层。减少动态效果、减少透明度和缩放期间关闭光斑。
底栏阴影使用固定轮廓，缩放期间暂停绘制。
页面切换使用无动画事务，避免整页图表和列表参与弹簧合成。

Apple 在 macOS 26 提供 `GlassEffectContainer` 和
`NSGlassEffectContainerView`，可合并多个玻璃效果的渲染工作。
本机构建 SDK 和系统为 macOS 15，无法运行该系统液态玻璃 API。
参考 [SwiftUI 文档](https://developer.apple.com/documentation/SwiftUI/Applying-Liquid-Glass-to-custom-views)、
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
