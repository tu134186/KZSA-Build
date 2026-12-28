include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = KZPrefs

KZPrefs_FILES = Common/KZPrefsState.mm Zip/KZZip.m Lists/KZPickListController.mm Lists/KZPresetListController.mm Lists/KZDanceListController.mm Diag/KZDiagController.mm Diag/KZDiagData.mm UI/KZPrefs.mm UI/KZIconCells.mm UI/KZSubPage.mm UI/KZSegmentedCell.mm UI/DIFxColorCell.mm UI/KZIslandBGPage.mm
KZPrefs_INSTALL_PATH = /Library/PreferenceBundles
KZPrefs_FRAMEWORKS = UIKit Foundation UniformTypeIdentifiers
KZPrefs_CFLAGS = -fobjc-arc
KZPrefs_LDFLAGS = -undefined dynamic_lookup -lz

include $(THEOS_MAKE_PATH)/bundle.mk
