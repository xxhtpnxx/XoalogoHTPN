ARCHS = arm64
TARGET := iphone:clang:latest:15.0
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = XoalogoHTPN

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = XoalogoHTPN

XoalogoHTPN_FILES = main.m HTPNPicker.m HTPNEditor.m Inpaint.cpp
XoalogoHTPN_CFLAGS = -fobjc-arc -O3 -Wno-unused-command-line-argument -Wno-error
XoalogoHTPN_CCFLAGS = -std=c++14 -O3
XoalogoHTPN_FRAMEWORKS = UIKit Foundation CoreGraphics ImageIO Photos
XoalogoHTPN_LIBRARIES = c++
XoalogoHTPN_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/application.mk
