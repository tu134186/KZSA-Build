# KZSA 2.9.8

1. 改名：歌词掉落 → 歌词粒子（原版名字，主页那一行/页面标题都改了）
2. 自选颜色：改成原版自己写的取色器 `DIFxColorCell`（prefs/Controllers.m 原样搬）
   - 行尾一个 26pt 色块，显示当前颜色
   - 点一行弹系统调色盘（色谱/色卡/吸管）
   - 选完写 `#RRGGBBAA`，并自动把「粒子颜色」切到「自选色」
   - 只改一处接线：偏好域改成 `xc.lzsxcl.dynamic.prefs`

歌词粒子本体 `DILyricScatter373.inc` 依旧零改动。
