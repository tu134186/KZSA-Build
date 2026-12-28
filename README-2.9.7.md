# KZSA 2.9.7：把原码「挑歌词」那一段补全

## 补齐的原码（Tweak.mm `diActivityTextApply`）

| 原码片段 | 之前 | 现在 |
|---|---|---|
| `root` 不在窗口 / 宽度 < 120 → 不处理 | 漏 | 补 |
| 收集时的 `header` 识别 | 漏 | 补 |
| `header` 优先，否则去掉被包含的嵌套视图 → `targets` | 漏 | 补 |
| **`stable` 要求 宽≥100 且 高≥45**（把歌名、时间这些小字排除） | 漏 | 补 |
| 没有 `stable` → `diLSWriteLyric(nil, nil)` | 漏 | 补 |
| `diLSWriteLyric(root, cands)` | 传错集合 | `diLSWriteLyric(root, stable)` |

只省掉「文字位置」「文字颜色」两段（这两个功能本来就没搬，位置改动还会让岛抖动）。

## 没动的

- `DILyricScatter373.inc`（掉落本体）：零改动
- 设置页：跟 2.9.3 一样
- `diActivityTextLayout`（VC 布局 hook）、`diActivityLayout`（素材视图 0.3s 心跳）：照原码

## 装

Filza 安装 → `killall -9 SpringBoard` → 放歌 → **长按灵动岛展开**（原码要求 root 宽度 ≥120、歌词块高 ≥45，紧凑态本来就不出字）。
