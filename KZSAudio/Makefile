ARCHS ?= arm64 arm64e
TARGET = iphone:clang:latest:15.0
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = KZSAudio
KZSAudio_FILES = DIAudio.mm
KZSAudio_FRAMEWORKS = AudioToolbox
KZSAudio_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries

include $(THEOS_MAKE_PATH)/tweak.mk
