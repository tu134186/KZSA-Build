# KZSA 2.9.20

按用户要求删掉两个模块：

- **律动与频谱**（KZRhythm，连同给它的数据源 KZSAudio 一起删）
- **组件隐藏**（KZWidgetHide）

现在模块只剩 3 个：**彩色岛渐变、边框与发光、隐藏药丸黑底**。
其余（左岛眼睛 / 右岛跳舞 / 歌词粒子）不变。

## 删了什么

- `src/Modules/KZRhythm/`、`src/Modules/KZWidgetHide/` 两个目录
- `KZSAudio/` 子工程（mediaserverd 频谱采样，只服务律动）
- `KZPrefs/Resources/Rhythm.plist`、`WidgetHide.plist`，Root.plist 里对应两行
- `KZModuleRegistry.mm` 里对应两行 + import
- `Makefile`：`SUBPROJECTS += KZPrefs`（去掉 KZSAudio）
- `KZSA.plist`：Filter 去掉 `chronod`（那是组件隐藏用的）
- postinst 里 KZSAudio 的 chown/chmod 注掉

照旧：Filza 打开 deb → 安装 → 注销。
