# 第三方来源与许可说明

## DriftIsland 背景模块

本版本移植/引用的上游文件：

- `DIIslandBackground324.inc`（独立灵动岛宿主、双状态播放器、异步素材加载、视频轨裁切、播放循环、几何同步）
- `DIBackgroundAnimation327.inc`（Core Animation 几何动画镜像）

来源：用户提供的 `参考插件-DriftIsland-源码.zip`，项目包名 `com.abgg332.driftisland`，其 `control` 文件标注作者为「独白」。

KZSA 2.7.5 保留了上游实现中的原始注释与实现主体，并增加 KZSA 的偏好设置、素材路径、诊断和 GIF 解码适配。

**许可核验提醒：**用户提供的 DriftIsland 压缩包中没有找到覆盖上述两个背景源码文件的根目录 LICENSE/COPYING 文件。压缩包内的 `touchviz/LICENSE` 是 Touch-Viz 的 MIT 许可证，不能据此推定 DriftIsland 背景源码也采用 MIT。仅注明来源并不等于获得许可。发布或再分发前，应向原作者确认该两份源码的许可/授权，并按其要求保留版权与许可证文本。

## KZSA 自有适配

以下部分为 KZSA 适配代码：
- KZSA 的素材目录与 `kKZKeyBGSet` 偏好读取
- `kKZKeyEnabled` / `kKZKeyBGOn` 开关映射
- GIF 的 ImageIO 解码适配（上游 `DIIslandBackground324.inc` 的背景模块本身只处理静态图片与视频，不含 GIF 动画播放器）
- KZSA 的 `KZBGInvalidate`、`KZBGRemoveAll`、`KZContainerBGSync`、`KZBGSyncAll` API 桥接

