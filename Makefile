ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

SUBPROJECTS += KZPrefs

TWEAK_NAME = KZSA
KZSA_FILES = src/Common/KZCommon.mm src/Core/Tweak.xm src/Eye/KZEye.xm src/Dance/KZDance.xm src/Vendor/LyricScatter/KZLSGlue.mm \
              src/Vendor/IslandBG/KZIslandBGGlue.mm src/Vendor/IslandBG/particles/ParticleEffect.mm
KZSA_CFLAGS = -fobjc-arc -std=c++17 -ferror-limit=0 -Wno-unused-function -Wno-unused-variable -Wno-comment -I$(THEOS_PROJECT_DIR)/src/Vendor/IslandBG -I$(THEOS_PROJECT_DIR)/src/Vendor/IslandBG/particles
KZSA_FRAMEWORKS = UIKit Foundation QuartzCore AVFoundation ImageIO CoreMedia CoreGraphics MediaPlayer CoreFoundation
KZSA_LDFLAGS = -undefined dynamic_lookup

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/aggregate.mk
