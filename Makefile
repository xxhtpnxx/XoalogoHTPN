TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = MobileSlideShow

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = XoalogoHTPN
XoalogoHTPN_FILES = Tweak.m HTPNEditor.m HTPNPicker.m Inpaint.cpp
XoalogoHTPN_CFLAGS = -fobjc-arc -O3 -Wno-unused-command-line-argument -Wno-error
XoalogoHTPN_CCFLAGS = -std=c++14 -O3
XoalogoHTPN_FRAMEWORKS = UIKit Foundation CoreGraphics ImageIO Photos
XoalogoHTPN_LIBRARIES = c++

include $(THEOS_MAKE_PATH)/tweak.mk
