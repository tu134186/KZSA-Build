# KZSA 2.9.10

这版**没有加新功能**，是把源码包里「名不副实」的东西收拾干净 + 修一个会坑以后设置项的坑。

## 一、删掉「岛背景」整块

2.9.x 的主线里这个功能早就没编进去了（Makefile 没编、主页没入口），但代码和符号还留在包里，看着像有、其实没有。这版彻底删干净：

- `src/Background/KZBG.xm`、`src/Background/KZBGAPI.h`（整个目录删除）
- `KZPrefs/Lists/KZBGListController.mm`（背景素材选择器）
- 5 个背景偏好键常量：`kKZKeyBGOn` / `BGSet` / `BGScale` / `BGOffX` / `BGOffY`（两个进程的常量表、偏好快照列表、恢复默认里的清理）
- 2 个背景素材函数：`KZBGRootEnsure()`、`KZBGFileNames()`
- 「功能说明」弹窗里两条背景说明
- `借鉴声明-NOTICE.md` 里对应的段落（改成只声明歌词粒子的出处）

> 想哪天恢复，从 2.9.9 源码包里把那几个文件拷回来、Makefile 两行加回去即可（2.9.9 里代码是完整的）。

## 二、修「偏好域」那个坑（重要）

以前 `KZPrefs` 的 `CFBundleIdentifier` 是 `com.minis.kzsa.prefs`，但插件实际读的是 `com.minis.kzsa`。
之所以能用，是因为主页/子页控制器都**手动重写**了 `setPreferenceValue:specifier:` / `readPreferenceValue:`，走 `KZPrefSet`。

**坑在哪**：以后如果加了「不经这两个控制器」的控件（比如把开关直接写进 `Root.plist`、或新写一个 `PSListController` 子类忘了重写），它就会写到 `.prefs` 域 → 表现为「开关拨了没反应」。

**这版的修法**：把 `KZPrefs/Resources/Info.plist` 的 `CFBundleIdentifier` 改成 `com.minis.kzsa`，让系统默认写域就等于插件读的域；原来的手动重写照旧保留（双保险，行为不变）。

`tests/check_prefs.py` 里加了断言：`CFBundleIdentifier` 必须等于 `com.minis.kzsa`，以后谁改错 CI 直接红。

## 三、顺手修的默认值漂移

`KZEye.plist` 里两个呼吸参数的默认值和代码对不上（用户没动过滑块时，界面显示的和实际跑的不是一个数）：

| 项 | 设置页原显示 | 代码实际 | 现在 |
|---|---|---|---|
| 呼吸快慢 `breatheDur` | 1.2 | 0.5 | **统一 0.5** |
| 闪到多暗 `breatheMin` | 0.1 | 0.30 | **统一 0.3** |

取的是代码的值，所以实际观感不变，只是界面不再骗人。

## 四、交付件补齐

- 新增 `build.sh`：本地一条命令编译 + 版本一致性自检 + 出 deb。
  `THEOS=~/theos ./build.sh`
- 新增 `release.sh`：把 deb + 源码 zip + 本说明打成一个总包。
  `./release.sh packages/KZSA-2.9.10.deb 描述词`
- `tests/check_prefs.py` 扩写：
  - 主域（`com.minis.kzsa`）现在查 Root / KZEye / KZDance 三个 plist（以前只查 Root，等于什么都没查）
  - 歌词域（`xc.lzsxcl.dynamic.prefs`）12 个键必须都被 `DILyricScatter373.inc` 读到（多一个少一个都报错）
  - 歌词键不许混进主域常量
  - `CFBundleIdentifier` 必须是 `com.minis.kzsa`
- CI 触发加了源码路径：推 `src/**`、`KZPrefs/**`、`Makefile`、`control`、`VERSION.txt`、`layout/**`、`KZSA.plist` 都会自动编译（以前只有改 `.ci/build-request` 才编）。
- 源码包内补上本 README（2.9.9 的源码包里缺自己的说明，只到 2.9.8）。

## 五、没动的

- 歌词粒子本体 `DILyricScatter373.inc`：零改动
- 写轮眼 / 跳舞 / 拉长逻辑：零改动
- 2.9.9 修过的「自选颜色」那一行：保持不变

## 六、安装

Filza 打开 deb → 安装 → `killall -9 SpringBoard`（或直接重启）。

验证：设置里「写轮眼」→ 主页应只有 3 个功能页（左岛眼睛 / 右岛跳舞 / 歌词粒子）+ 工具组，**没有「岛背景」**。

## 七、排障

| 现象 | 怎么办 |
|---|---|
| 设置页打不开 | 确认 `/Library/PreferenceBundles/KZPrefs.bundle` 存在；`killall -9 Preferences` |
| 改了设置不生效 | 看诊断信息里的 `ver` 是不是 2.9.10；确认偏好域是 `com.minis.kzsa` |
| 歌词不出粒子 | 放歌 → **长按灵动岛展开**（原码要求展开态才出字） |
| 想要岛背景 | 本版已删；需要的话回退 2.9.9 |

## 八、版本历史

- 2.9.10：删岛背景整块；修偏好域（bundle id）；修呼吸参数默认值；补 build.sh / release.sh；自检脚本扩写；CI 触发加源码路径
- 2.9.9：修「自选颜色」行 hex 文字与色块重叠
- 2.9.8：改名歌词粒子；自选颜色改用原版 `DIFxColorCell`
- 2.9.7：补全原码「挑歌词」规则（header 优先 / stable 宽≥100 高≥45）
- 2.9.6：补素材视图 0.3s 心跳
- 2.9.5：删掉自写的桌面歌词
- 2.9.4：照原码搬「桌面歌词」
- 2.9.3：消失效果/粒子颜色改整行分段按钮
