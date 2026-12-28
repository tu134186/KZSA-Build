# 借鉴声明（NOTICE）

本插件（KZSA）的「歌词粒子」模块（`src/Vendor/LyricScatter/DILyricScatter373.inc`）
**逐字照抄自以下开源项目**（未做修改）：

- **漂流岛 DriftIsland** v3.2.90
  - 作者：独白
  - 源码：https://github.com/abgg332/driftisland-pub
  - 采用范围：歌词粒子本体 `DILyricScatter373.inc`、以及它调用的「挑歌词」逻辑
    （`diActivityTextApply` 等，搬在 `KZLSGlue.mm` 里）

`KZLSGlue.mm` 只做三件事：补齐那个 `.inc` 需要的 6 个外部符号、提供两个入口
（SpringBoard 侧安装 / MediaRemoteUI 侧写歌词）、以及照原码搬过来的挑歌词函数。

说明：DriftIsland 仓库根目录未附带 LICENSE 文件（只有它内嵌的 touchviz 子项目带 MIT 许可）。
本项目按其公开源码的实现使用；若原作者认为不妥，可联系删除。

---

本插件其余模块为自己编写：
- 写轮眼 / 录屏红点替换（`src/Eye/KZEye.xm`）
- 193pt 灵动岛拉长 / 右岛素材（`src/Dance/KZDance.xm`）
- 设置界面（`KZPrefs`）

> 2.9.10 起已整体移除「岛背景（GIF / MP4）」模块（`src/Background/` 与
> `KZPrefs/Lists/KZBGListController.mm`），本声明中不再涉及该功能。
