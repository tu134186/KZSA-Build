# KZSA 2.9.6：补上原码的第二个驱动（掉一会就停的问题）

## 原因

原版让歌词一直掉，靠的是**两个**触发点：

1. `MRUActivityNowPlayingViewController` 的 `viewDidLayoutSubviews`（2.9.5 已搬）
2. 岛素材视图（`MRUFlippingArtworkView` / `MRUActivityArtworkView` / `MRUArtworkView`）
   的 `layoutSubviews`，里面每 0.3s 补调一次文字处理 —— **2.9.5 漏了这一个**

只挂第 1 个时：灵动岛布局一次之后就不再重排，歌词心跳（`ts`）超过 7 秒就被判定过期，
再不出新字 —— 表现就是「掉一会儿就停了」。

## 2.9.6 补的（还是他的原码）

在 `src/Vendor/LyricScatter/KZLSGlue.mm` 里补三样：

| 搬入 | 出处 |
|---|---|
| `diActivityAncestorVC` | Tweak.mm 原文 |
| `diActivityClassNames`（三个素材类按优先级） | Tweak.mm 原文 |
| `diActivityLayout`（素材视图 layoutSubviews + 0.3s 节流那段） | Tweak.mm 原文，只去掉跟专辑遮罩有关的两行 |

两个 hook 都走同一句 `diLSWriteLyric(root, cands)`，`DILyricScatter373.inc` 依旧零改动。

## 装

Filza 点 deb → 安装 → `killall -9 SpringBoard`，放歌。
