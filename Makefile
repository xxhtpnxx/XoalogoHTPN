export ARCHS = arm64
export TARGET := iphone:clang:latest:15.0
export THEOS_PACKAGE_SCHEME = rootless
THEOS_PLATFORM_DEB_COMPRESSION_TYPE = gzip
INSTALL_TARGET_PROCESSES = XoalogoHTPN

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = XoalogoHTPN

XoalogoHTPN_FILES = main.m HTPNPicker.m HTPNDateRange.m HTPNEditor.m HTPNBatch.m HTPNSource.m HTPNRunSheet.m HTPNPreview.m HTPNStyleBar.m HTPNSegment.mm HTPNLama.mm HTPNSharp.mm Inpaint.cpp Light.cpp Dehaze.cpp Style.cpp
XoalogoHTPN_CFLAGS = -fobjc-arc -O3 -Wno-unused-command-line-argument -Wno-error
XoalogoHTPN_CCFLAGS = -std=c++14 -O3
XoalogoHTPN_FRAMEWORKS = UIKit Foundation CoreGraphics ImageIO Photos CoreML CoreVideo
XoalogoHTPN_LIBRARIES = c++
XoalogoHTPN_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/application.mk

SUBPROJECTS += Share
include $(THEOS_MAKE_PATH)/aggregate.mk
