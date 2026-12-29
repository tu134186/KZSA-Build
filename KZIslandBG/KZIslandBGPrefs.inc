// 来源 DriftIsland 3.2.90 / 作者 独白 / Tweak.mm 行 1306,1386-1405
    enabled = pBool(@"enabled", NO);
    diEnhBorderOn = enabled && pBool(@"diEnhOn", NO);
    diEnhBorderFlowOn = pBool(@"diEnhBorderFlow", YES);
    diEnhBorderFlowStyle = (int)pInt(@"diEnhBorderFlowStyle", 0);
    if (diEnhBorderFlowStyle < 0) diEnhBorderFlowStyle = 0;
    if (diEnhBorderFlowStyle > 4) diEnhBorderFlowStyle = 4;
    diEnhShadowFlow = pBool(@"diEnhShadowFlow", NO);
    diEnhBorderGlobal = pBool(@"diEnhBorderGlobal", YES);
    diEnhBorderW = pDouble(@"diEnhBorderW", 2.0);
    if (diEnhBorderW < 0) diEnhBorderW = 0; if (diEnhBorderW > 8) diEnhBorderW = 8;
    diEnhColorA = diColorFromHex(pString(@"DIEnhColorA")) ?: [UIColor colorWithRed:0.65 green:0.30 blue:1.00 alpha:1.0];
    diEnhColorB = diColorFromHex(pString(@"DIEnhColorB")) ?: [UIColor colorWithRed:0.65 green:0.30 blue:1.00 alpha:1.0];
    diEnhShadowOn = enabled && pBool(@"diEnhShadowOn", NO);
    diEnhShadowAngle = pDouble(@"diEnhShadowAngle", 90.0);
    if (diEnhShadowAngle < 0) diEnhShadowAngle = 0; if (diEnhShadowAngle > 360) diEnhShadowAngle = 360;
    diEnhShadowDist = pDouble(@"diEnhShadowDist", 12.0);
    if (diEnhShadowDist < 0) diEnhShadowDist = 0; if (diEnhShadowDist > 40) diEnhShadowDist = 40;
    diEnhShadowPower = pDouble(@"diEnhShadowPower", 70.0);
    if (diEnhShadowPower < 0) diEnhShadowPower = 0; if (diEnhShadowPower >100) diEnhShadowPower = 100;
    diEnhShadowBreath = pBool(@"diEnhShadowBreath", NO);
    diEnhShadowColor = diColorFromHex(pString(@"diEnhShadowHex")) ?: [UIColor colorWithRed:0.55 green:0.30 blue:1.00 alpha:1.0];

// ---- 素材位（324）依赖的全局与赋值：逐字抄自 Tweak.mm ----
// [Tweak.mm 行 693] 全局声明已移到 KZIslandBG.xm 文件作用域（放在函数里会变成局部变量）
// [Tweak.mm 行 1408-1424]
    expandOn = pBool(@"expandOn", YES);
    spectrumOn = pBool(@"spectrumOn", NO);
    materialOn = pBool(@"materialOn", YES);
    animFPS = pDouble(@"animFPS", 50);
    double adj = pDouble(@"animScaleAdj", 0);
    if (adj < -20) adj = -20; if (adj > 20) adj = 20;
    animScale = 1 + adj * 0.1;
    if (animScale < 0.1) animScale = 0.1;
    animOffsetX = pDouble(@"animOffsetX3", 0);
    animOffsetY = pDouble(@"animOffsetY3", 0);
    animFolder = pString(@"animFolder");
    if (animFPS < 10) animFPS = 10; if (animFPS > 200) animFPS = 200;
    if (animOffsetX < -50) animOffsetX = -50; if (animOffsetX > 50) animOffsetX = 50;
    if (animOffsetY < -50) animOffsetY = -50; if (animOffsetY > 50) animOffsetY = 50;
