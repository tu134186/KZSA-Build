ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

SUBPROJECTS += KZPrefs

TWEAK_NAME = KZSA
KZSA_FILES = src/Common/KZCommon.mm src/Core/Tweak.xm src/Eye/KZEye.xm src/Dance/KZDance.xm src/Mid/KZMid.xm src/Canvas/ICTweak.m src/Canvas/ICShared.m
KZSA_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness
KZSA_FRAMEWORKS = UIKit Foundation QuartzCore AVFoundation ImageIO CoreMedia CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/aggregate.mk
