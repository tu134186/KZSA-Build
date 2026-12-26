# 借鉴声明（NOTICE）

本插件（KZSA）的「岛背景」模块（`src/Background/KZBG.xm` / `KZBGAPI.h`）
在实现上**借鉴并采用了以下开源项目的做法**：

- **漂流岛 DriftIsland** v3.2.90
  - 作者：独白
  - 源码：https://github.com/abgg332/driftisland-pub
  - 采用的做法：
    1. 素材层用 `insertSubview:atIndex:0` 垫到灵动岛容器最底层（系统图标文字照常画在上面）
    2. **每个岛容器各挂一个自己的素材层**，层自带 `CADisplayLink`，
       每帧把 frame 对齐到宿主 `presentationLayer.bounds`（外扩 2pt），圆角跟着宿主
    3. 视频层 `+layerClass` 返回 `AVPlayerLayer`，`AVQueuePlayer + AVPlayerLooper` 循环，
       muted，并剥掉音轨
    4. 音频会话只设类别 `AVAudioSessionCategoryAmbient` + `MixWithOthers`，**绝不 setActive**
    5. 摘掉系统铺在岛底的黑色 HDR 增益图 `_SBGainMapView`（否则中间看不到素材）
    6. 几何静止时 displaylink 降到 30fps 省电

**2.7.6 起：以下代码块是直接照抄 DriftIsland 的源码**（保留原注释思路，改了类名/日志调用）：
- `DIVideoView +loadVideo:` 的「AVMutableComposition 只保留视频轨、剥掉音轨」做法
- `DIVideoView -syncFrameToHost` 的「每帧对齐 presentationLayer.bounds，外扩 2pt；
  cornerRadius 跟宿主；几何静止降 30fps」做法
- `DIVideoView` 的「播放器 2 秒起不来就重播/重载」看门狗
- `setupAudioSession` 的「只设 Ambient+MixWithOthers、绝不 setActive」
- `_SBGainMapView` 摘除（rascalblackpill 0.1 的做法）

说明：DriftIsland 仓库根目录未附带 LICENSE 文件（只有它内嵌的 touchviz 子项目带 MIT 许可）。
本项目按其公开源码的做法/代码实现；若原作者认为不妥，可联系删除。

另外，本插件还使用了自己写的模块：
- 写轮眼 / 录屏红点替换（KZEye）
- 193pt 灵动岛拉长 / 右岛素材（KZDance）
- 岛背景素材选择界面（KZPrefs）
