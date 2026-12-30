/* Only arbitrate the legacy recording VIDEO overlay. Keep the original recOn
 * preference/material intact; GIF/PNG/image overlays are owned by RecordEyeX
 * while one of its material modes is active. Never gate music/audio analyzers. */
static BOOL diRecordEyeXOwnsIndicator363(void) {
    static CFTimeInterval checked = 0;
    static BOOL owns = NO;
    CFTimeInterval now = CACurrentMediaTime();
    if (checked && now - checked < 0.5) return owns;
    checked = now;
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.wkk.recordeyex.plist"];
    BOOL on = d[@"enabled"] ? [d[@"enabled"] boolValue] : YES;
    /* 3.1.64: the source adapter controls the vendor's sequence mode in memory.
     * Query actual readiness, not the removed photo/ZIP preference switches. */
    extern BOOL DIRecordingFramesReady364(void);
    BOOL seq = DIRecordingFramesReady364();
    owns = on && seq;
    return owns;
}
