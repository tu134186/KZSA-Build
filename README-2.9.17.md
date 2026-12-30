# KZSA 2.9.17

**边框与发光、彩色岛渐变 两个模块改成 100% 逐字搬运 DriftIsland 原码 + 胶水**（和歌词粒子同一套做法）。

## 为什么改

2.9.16 里这 4 个模块（边框与发光 / 彩色岛 / 隐藏药丸 / 律动频谱）是重写版，不是原码。
这一版把其中 **边框与发光（IslandFx）** 和 **彩色岛渐变（ColorIsland）** 改回逐字块，
做法与 `DILyricScatter373.inc` 一致：原码一字不改进 `.inc`，手写的只有胶水 `.mm`。

## 结构

```
src/Modules/KZIslandFx/
  KZIslandFxCode.inc      逐字块：Tweak.mm 7113-8320 的边框/发光段 + 依赖的共享段
                          （每段前有 // [Tweak.mm 行 a-b] 标注；共 118 段 / 1290 行）
  KZIslandFxForward.inc   自动生成的前置声明（非原码，只解决先用后定义）
  KZIslandFxGlue.mm       胶水：kDomain、refreshPrefs 的 diEnh* 取值行、五件套入口
  KZIslandFxAPI.h         模块五件套声明

src/Modules/KZColorIsland/
  KZColorIslandCode.inc   逐字块：Tweak.mm 10291-10695 彩色岛段 + 依赖的星空/粒子/共享段
                          （共 132 段 / 1138 行）
  particles/              粒子引擎目录（原作者 particles/ 整目录原样拷入）
  KZColorIslandForward.inc / KZColorIslandGlue.mm / KZColorIslandAPI.h
```

胶水里只有 3 类东西：`kDomain`（指到本模块自己的偏好域，`com.minis.kzsa.IslandFx` / `com.minis.kzsa.ColorIsland`）、
原码 `refreshPrefs` 里 diEnh 那几行取值、五件套入口（Install / Tick / Reapply / Uninstall / Enabled）。

## 配置键

- IslandFx：沿用原版键名（enabled / diEnhOn / diEnhBorderGlobal / diEnhBorderFlow / …），设置页照旧能拨。
- ColorIsland：总开关的键改成原版键名 **colorIslandOn**（原 `enabled`），默认 true；`colorIslandFlow`、`colorIslandColors` 不变。
- Makefile 增加 `$(wildcard src/Modules/*/particles/*.mm)` 把粒子引擎编进去。

## 还没动的

- **隐藏药丸（KZPillHide）** 与 **律动与频谱（KZRhythm）** 仍是 2.9.16 的重写版，还没做逐字搬运。
  它们的闭包依赖比这两个大得多（上游 Tweak.mm 里跟锁屏/控制中心/播放器逻辑缠在一起），下一步再做。
- 组件隐藏（KZWidgetHide）2.9.16 起本来就是逐字版（DIWidgetHide.mm 416 行里 408 行逐字）。

## 版本

- 2.9.17（`VERSION.txt` / `control` / `KZPrefs Info.plist` / `KZ_VER` 四处一致）
- 双架构（arm64 + arm64e），macOS 通道构建（run 52675450975 success，commit b02fad7）

## 安装

Filza 打开 deb → 安装 → 注销。覆盖安装即可。

## 版本历史

- 2.9.17：边框与发光、彩色岛渐变改逐字块 + 胶水（DriftIsland 原码一字不改）
- 2.9.16：SpringBoard 崩溃修复（眼睛淡入改 CABasicAnimation）
- 2.9.10-Modular：模块化基线
