# KZSA 2.9.16 修复记录

## SpringBoard 崩溃修复

针对 2026-12-29 的 SpringBoard 崩溃日志，崩溃栈落在 `KZInjectInto` 的 `+[UIView animateWithDuration:delay:options:animations:completion:]`，调用路径来自 `KZEyeRelayoutAll` 和 NSTimer。

本版将新建写轮眼时的 UIView block 淡入动画替换为直接作用于 `UIImageView.layer` 的 `CABasicAnimation`。淡入时长仍为 0.18 秒，保留原有视觉效果，同时避免动画 block 捕获视图对象。

## 版本

源码包版本更新为 2.9.16。

## 验证说明

已检查修改位置、版本元数据和源码包结构。当前执行环境没有 Theos / iOS SDK，无法在此处完成 arm64/arm64e 编译或真机 SpringBoard 稳定性验证；安装前应使用 Theos 构建，并在设备上验证录屏启停、锁屏/解锁及动态岛展开收起。
