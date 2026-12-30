# KZSA 2.9.19

**三个模块（边框与发光 / 彩色岛渐变 / 律动与频谱）也加上「调色板」了** —— 和歌词粒子页一样，
点颜色那行会弹系统取色盘（网格 / 光谱 / 滑块），选完直接写回。

基线 = **2.9.17**（2.9.18 的「整份 Tweak.mm」路线已作废，不采用）。

## 改了什么

### 1. DIFxColorCell 支持模块域

原来这个取色行只认歌词粒子的域（`xc.lzsxcl.dynamic.prefs`）。
现在它会问宿主页控制器要域（`kzDomain`）：

- 歌词粒子页 → 还是 `xc.lzsxcl.dynamic.prefs`
- 模块页（`KZModulePageController`）→ `com.minis.kzsa.<模块名>`

写回后通知也按域发：`<域>.changed`，模块会立刻 Reapply。

### 2. 颜色写 6 位 hex（模块），歌词保持 8 位

- 歌词粒子解析器吃 `#RRGGBBAA`（原样不动）
- 模块的原码解析器（diColorFromHex）吃 `#RRGGBB`，写 8 位会串色 → 模块页写 `#RRGGBB`

### 3. 三个模块的颜色行换成取色行

- **边框与发光**：边框颜色一（DIEnhColorA）、边框颜色二（DIEnhColorB）、发光颜色（diEnhShadowHex）
  → DIFxColorCell
- **律动与频谱**：起始颜色（SpectrumColorA）、结束颜色（SpectrumColorB） → DIFxColorCell
- **彩色岛渐变**：原来的单行「三色渐变（HEX，逗号分隔）」拆成 **渐变颜色一 / 二 / 三** 三行取色
  （键 colorIslandColorA/B/C）；胶水 `kzciSyncColors()` 把三个色拼回原码读的
  `colorIslandColors`（"#B5CCFF,#C6A8FF,#FFC6DE"），原码一字不改。

## 构建

- 版本 2.9.19（VERSION / control / Info.plist / KZ_VER 四处一致）
- 分支 kzsa-2.9.19，commit c2c575b，run 52694295298
- KZSA.dylib FAT arm64+arm64e

## 安装

Filza 打开 deb → 安装 → 注销。覆盖安装即可。
