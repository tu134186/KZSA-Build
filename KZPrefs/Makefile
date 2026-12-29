include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = KZPrefs

KZPrefs_FILES = DriftUI/Controllers.m DriftUI/DISpectrumPreview.m DriftUI/DIGlobalSwitch.m DriftUI/DISaoqiangPatch.m DriftUI/DISaoqiangGlobalSwitchPage.m DriftUI/WaveColor/MRWRWaveformSettingsController.m DriftUI/WaveColor/MRWRColorPickerCell.m DriftUI/WaveColor/MRWRTheme.m DriftUI/WaveColor/MRWRPreferences.m Common/KZPrefsState.mm Zip/KZZip.m Lists/KZPickListController.mm Lists/KZPresetListController.mm Lists/KZDanceListController.mm Diag/KZDiagController.mm Diag/KZDiagData.mm UI/KZPrefs.mm UI/KZIconCells.mm UI/KZSubPage.mm UI/KZSegmentedCell.mm UI/DIFxColorCell.mm
KZPrefs_INSTALL_PATH = /Library/PreferenceBundles
KZPrefs_FRAMEWORKS = UIKit Foundation QuartzCore UniformTypeIdentifiers AVFoundation ImageIO MediaPlayer PhotosUI CoreMedia
KZPrefs_PRIVATE_FRAMEWORKS = Preferences
KZPrefs_CFLAGS = -fobjc-arc -Wno-unused-function -Wno-unused-variable -Wno-comment -ferror-limit=0 -IKZPrefs -IKZPrefs/DriftUI
KZPrefs_LDFLAGS = -undefined dynamic_lookup -lz

include $(THEOS_MAKE_PATH)/bundle.mk
