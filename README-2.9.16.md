# KZSA 2.9.16

修 SpringBoard 崩溃：**新建写轮眼时的淡入动画从 UIView block 动画改成 CABasicAnimation**。

## 崩溃栈

```
KZInjectInto
  → +[UIView animateWithDuration:delay:options:animations:completion:]
调用路径：KZEyeRelayoutAll / NSTimer
```

这条注入路径由 SpringBoard 定时器高频触发（每次 tick 都会对跟踪到的宿主重排一遍）。
系统重建 accessory / 释放旧视图的边界上，UIKit 的 block 动画初始化可能对已失效的动画目标做 retain，
导致 SpringBoard 主线程 EXC_BAD_ACCESS。

## 修法

新建写轮眼时不再用 `[UIView animateWithDuration:...]` 淡入，改成直接给图案层的 `CALayer` 加
`CABasicAnimation`（keyPath = `opacity`，0 → 1，0.18 秒，key = `kzeye.fadein`）：

- 动画时长和观感不变（还是 0.18 秒淡入）
- 不产生动画 block，也就不捕获视图对象，绕开上面那条崩溃路径
- 其余逻辑（隐藏红点、呼吸、布局、清理）一字未改

改动只在 `src/Eye/KZEye.xm` 的 `KZInjectInto`。

## 版本

- 2.9.16（`VERSION.txt` / `control` / `KZPrefs Info.plist` / `KZ_VER` 四处一致，CI 已校验）
- 双架构（arm64 + arm64e），走 macOS 通道构建（3 个二进制均为 FAT：KZSA.dylib / KZSAudio.dylib / KZPrefs）

## 这个包是哪条线

本包是**模块化那条线**（源码目录 KZSA-2.9.10-Modular），设置页里有：

- 左岛眼睛、右岛跳舞、歌词粒子
- 组件隐藏、彩色岛渐变、边框与发光、隐藏药丸黑底、律动与频谱
- 附带 KZSAudio（mediaserverd 频谱采样）

**注意**：它不包含 main 线 2.9.11 / 2.9.12 的改动（定时器事件驱动省电、跳舞帧按需解码、岛变形闪跳舞修复等），
两条线是分开的。

## 安装

Filza 打开 deb → 安装 → `killall -9 SpringBoard`（或注销）。覆盖安装即可，设置不用重配。

## 验证

1. 设置页能打开（KZPrefs 双架构，不再报「未能载入软件包」）
2. 录屏启停、锁屏/解锁、灵动岛展开收起，观察 SpringBoard 是否还崩
3. 新建写轮眼时仍有 0.18 秒淡入

## 版本历史

- 2.9.16：SpringBoard 崩溃修复（眼睛淡入改 CABasicAnimation）
- 2.9.10-Modular：模块化基线（眼睛 / 跳舞 / 歌词粒子 / 组件隐藏 / 彩色岛 / 边框发光 / 隐藏药丸 / 律动频谱）
