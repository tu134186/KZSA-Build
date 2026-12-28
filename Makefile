ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

SUBPROJECTS += KZPrefs

TWEAK_NAME = KZSA
KZSA_FILES = src/Common/KZCommon.mm src/Core/Tweak.xm src/Eye/KZEye.xm src/Dance/KZDance.xm src/Vendor/LyricScatter/KZLSGlue.mm src/Vendor/IslandText/KZExpTextGlue.mm src/Vendor/IslandText/KZExpTextExport.mm src/Vendor/AlbumMask/KZAlbumMaskGlue.mm
KZSA_CFLAGS = -fobjc-arc -Wno-unused-function -Wno-unused-variable -Wno-comment -Wno-unused-but-set-variable
KZSA_FRAMEWORKS = UIKit Foundation QuartzCore AVFoundation ImageIO CoreMedia CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/aggregate.mk
