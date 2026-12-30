ARCHS ?= arm64 arm64e
TARGET = iphone:clang:latest:15.0
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk


SUBPROJECTS += KZPrefs KZSAudio

TWEAK_NAME = KZSA
KZSA_FILES = src/Common/KZCommon.mm src/Core/Tweak.xm src/Core/KZModuleRegistry.mm src/Eye/KZEye.xm src/Dance/KZDance.xm src/Vendor/LyricScatter/KZLSGlue.mm
# P0：模块源码通配纳入，之后新增模块零改 Makefile
KZSA_FILES += $(wildcard src/Modules/*/*.xm src/Modules/*/*.mm src/Modules/*/*.m)
# 逐字模块里的第三方粒子引擎（漂流岛 particles/ 原样拷入）
KZSA_FILES += $(wildcard src/Modules/*/particles/*.mm)
# 整份 DriftIsland Tweak.mm（逐字，去 init 构造）—— 4 个模块共用
KZSA_FILES += src/Vendor/DriftIsland/KZDriftIslandGlue.mm
KZSA_CFLAGS = -fobjc-arc -std=c++17 -ferror-limit=0 -Wno-unused-function -Wno-unused-variable -Wno-comment \
              -I$(THEOS_PROJECT_DIR)/src/Vendor/DriftIsland -I$(THEOS_PROJECT_DIR)/src/Modules/KZColorIsland/particles
KZSA_FRAMEWORKS = UIKit Foundation QuartzCore AVFoundation ImageIO CoreMedia CoreGraphics MediaPlayer CoreFoundation

KZSA_LDFLAGS = -undefined dynamic_lookup

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/aggregate.mk
