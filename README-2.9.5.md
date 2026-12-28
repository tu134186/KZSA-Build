# KZSA 2.9.5：歌词来源改回原码路径

## 2.9.4 错在哪

我 2.9.4 自己加了一个「桌面歌词」模块当歌词来源。那不是原版的路径（`DIPlayerEntry.mm`
根本没被编进 3.2.90），结果：歌词没取到、灵动岛长按展开会跳一下、还卡。**已整块删除。**

## 2.9.5 改的是什么（全是原作者代码）

原版歌词是这么拿到的：hook `MRUActivityNowPlayingViewController` 的
`viewDidLayoutSubviews`，用 `diTextIsCandidate` 把「文字层」筛出来，交给 `diLSWriteLyric`。

2.9.5 把这几段原样搬进 `src/Vendor/LyricScatter/KZLSGlue.mm`：

| 搬入的代码 | 出处 |
|---|---|
| `diTextIsClock` / `diTextHasLabelChild` / `diTextIsCandidate` | Tweak.mm |
| 候选收集循环 | `diActivityTextApply` 里那段 |
| `diActivityTextLayout` + `diActivityInstallTextHook` | Tweak.mm |
| `diLSWriteLyric(root, stable)` | 他自己末尾那一行 |

- `DILyricScatter373.inc`（掉落本体）依然一个字节没动
- 日志恢复成原样的空实现（2.9.3 就是这样）
- 「自选颜色」改回 2.9.3 的输入框（我自写的取色器已删除）

## 装

Filza 点 deb → 安装 → `killall -9 SpringBoard`

## 排查（如果还是不掉字）

放歌 → 长按灵动岛展开一次（原码要等它布局过才有文字层）→ 看是否掉字。
