include $(THEOS)/makefiles/common.mk

# 灵动背景独立模块（DriftIsland 3.2.90 第 1 章）
# 作为子工程编译，产物 KZIslandBG.dylib + KZIslandBG.plist 由 aggregate 并入同一个 deb。
# 只注入 SpringBoard；删掉这两个文件即整套功能下线，主插件 KZSA.dylib 不受影响。
TWEAK_NAME = KZIslandBG
KZIslandBG_FILES = KZIslandBG.xm particles/ParticleEffect.mm
KZIslandBG_CFLAGS = -fobjc-arc -ferror-limit=0 \
                    -Wno-unused-function -Wno-unused-variable -Wno-comment -Wno-unused-but-set-variable \
                    -I$(THEOS_PROJECT_DIR) -I$(THEOS_PROJECT_DIR)/particles
KZIslandBG_FRAMEWORKS = UIKit Foundation QuartzCore AVFoundation ImageIO CoreMedia CoreGraphics MediaPlayer CoreFoundation
KZIslandBG_LDFLAGS = -undefined dynamic_lookup

include $(THEOS_MAKE_PATH)/tweak.mk
