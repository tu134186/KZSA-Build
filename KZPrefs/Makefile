include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = KZPrefs

KZPrefs_FILES = KZPrefs.mm KZPrefsListControllers.mm KZZip.m
KZPrefs_INSTALL_PATH = /Library/PreferenceBundles
KZPrefs_FRAMEWORKS = UIKit Foundation UniformTypeIdentifiers
KZPrefs_CFLAGS = -fobjc-arc
KZPrefs_LDFLAGS = -undefined dynamic_lookup -lz

include $(THEOS_MAKE_PATH)/bundle.mk
