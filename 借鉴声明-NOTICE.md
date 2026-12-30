# 借鉴声明（NOTICE）

## 一、逐字照抄的模块

### 1. 歌词粒子（`src/Vendor/LyricScatter/DILyricScatter373.inc`）
**逐字照抄自**：**漂流岛 DriftIsland** v3.2.90（作者 独白，https://github.com/abgg332/driftisland-pub）
采用范围：歌词粒子本体 `DILyricScatter373.inc`、挑歌词逻辑（`diActivityTextApply` 等，搬在 `KZLSGlue.mm`）。

### 2. 组件隐藏（`src/Modules/KZWidgetHide/KZWidgetHide.xm`）
**逐字照抄自**：漂流岛 `DIWidgetHide.mm`（原实现移植自 RemoveWidgetBackground 1.7，Lessica / OwnGoal Studio，GPL/LGPL）。
仅做 4 处薄适配：偏好域改为 `com.minis.kzsa.WidgetHide`、总开关名统一为 `enabled`、门控函数 `KZWidgetHideGate()`、入口从 `__attribute__((constructor))` 改为 `KZWidgetHideBoot()` 由 Glue 调用；其余 400+ 行逐字未改。
> 本模块遵循上游 GPL/LGPL 许可，分发时请保留本声明与上游许可文本。

### 3. 音频 FFT 采样（`KZSAudio/DIAudio.mm`）
**逐字照抄自**：漂流岛 `DIAudio.mm`（0 改动），作为独立子 tweak 注入 `mediaserverd`，经 `127.0.0.1:41235` 输出 36 字节频谱包。

### 4. 彩色岛渐变（`src/Modules/KZColorIsland/KZColorIsland.xm`）
核心实现照抄漂流岛 `Tweak.mm:10291-10477`（渐变层、24 段流光关键帧、displayLink 智能降频、index 0 层级）；仅机械替换偏好读取为 `KZModPref*`、私有类与 layer 名加 `KZ` 前缀、补齐 3 个依赖函数。

## 二、按原逻辑适配重写（非逐字照抄）

漂流岛仓库根目录未附带 LICENSE（仅内嵌 touchviz 子项目带 MIT 许可）。以下模块参考其 3.2.90 公开的算法、参数语义与协议，因原段与 26,110 行主 dylib 全局状态深度耦合，按模块化契约独立重写：

| 模块 | 参考来源 | 说明 |
|---|---|---|
| `src/Modules/KZIslandFx/` | `Tweak.mm:7130-8120` | 双色边框 + 5 款流光 + 背部发光与呼吸；只读容器 bounds，不写 frame |
| `src/Modules/KZPillHide/` | `Tweak.mm:8556-9245`（rascalblackpill 0.1 移植） | 只改渲染状态 + 记账还原，展开态自动还原 |
| `src/Modules/KZRhythm/` | `Tweak.mm:22468-25381` + `wavecolor/Tweak.m` | 接收 `KZSAudio` 的 24 段频谱，柱状/镜像/点阵 3 种画法 |

本项目按其公开源码的实现使用；若原作者认为不妥，可联系删除。

## 三、KZSA 自研模块

- 写轮眼 / 录屏红点替换（`src/Eye/KZEye.xm`）
- 193pt 灵动岛拉长 / 右岛素材（`src/Dance/KZDance.xm`）
- P0 模块化骨架（`src/Core/KZModuleRegistry.mm`、`src/Common/KZCommon.mm` 模块能力、`tools/`）
- 设置界面（`KZPrefs`）

> 2.9.10 起已整体移除「岛背景（GIF / MP4）」模块（`src/Background/` 与
> `KZPrefs/Lists/KZBGListController.mm`），本声明中不再涉及该功能。

## 四、Linux 交叉编译 arm64e PAC 补丁

- `tools/patch_arm64e.py` / `tools/patch_arm64e_deb.py` 的 arm64e ObjC 指针认证编码
  （`__cfstring` isa diversity `0x6AE1`、`__objc_data` isa `0x6AE1` / superclass
  `0xB5AB`、DA key 2、addrDiv=1）参考自
  [Chenlin8023/LSTimeSeconds-iOS17](https://github.com/Chenlin8023/LSTimeSeconds-iOS17)
  `rootless/tools/patch_arm64e.py`，用于修复开源 clang-19 / Apple ld64-956 产物
  在 iOS 16+ `map_images -> readClass` 阶段缺少 PAC 导致的 SIGBUS。
- 2.9.15 进一步以 Xcode 官方编译的同源 arm64e 二进制（漂流岛 `DriftIsland.dylib` /
  `DIWidgetHide.dylib`）为基准逐条比对 `LC_DYLD_CHAINED_FIXUPS`，补齐开源 clang
  遗漏的两类认证指针：`__DATA_CONST,__const` 中 `__NSConcreteGlobalBlock` 的全局
  block isa（`0x6AE1`，缺失会导致 `MRMediaRemoteGetNowPlayingInfo` 内 `objc_msgSend`
  SIGBUS `0x105`）与 `__DATA,__objc_data` 中 `class_ro_t` 指针（auth rebase `0x61F8`），
  并对 `__objc_arrayobj` / `__objc_dictobj` / `__objc_intobj` / `__objc_doubleobj`
  预留同类处理。本工程增加了 `auth` 位幂等判断并封装为 deb 一键后处理
  （补丁 + `ldid -S` 重签 + 重打包）。
