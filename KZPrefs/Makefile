include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = KZPrefs

KZPrefs_FILES = Common/KZPrefsState.mm Zip/KZZip.m Lists/KZPickListController.mm Lists/KZPresetListController.mm Lists/KZDanceListController.mm Lists/KZMidListController.mm Diag/KZDiagController.mm Diag/KZDiagData.mm UI/KZPrefs.mm Canvas/ICRootListController.m Canvas/ICLibraryController.m Canvas/ICShared.m
KZPrefs_INSTALL_PATH = /Library/PreferenceBundles
KZPrefs_FRAMEWORKS = UIKit Foundation UniformTypeIdentifiers PhotosUI AVFoundation ImageIO CoreMedia CoreGraphics
KZPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-nullability-completeness
KZPrefs_LDFLAGS = -undefined dynamic_lookup -lz

include $(THEOS_MAKE_PATH)/bundle.mk
