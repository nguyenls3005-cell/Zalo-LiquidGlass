THEOS_PACKAGE_SCHEME ?= rootless
TARGET := iphone:clang:latest:26.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ZaloLiquidGlass

ZaloLiquidGlass_FILES = Tweak.m ZolaPush.m fishhook.c
ZaloLiquidGlass_CFLAGS = -fobjc-arc
ZaloLiquidGlass_FRAMEWORKS = Foundation Security UIKit QuartzCore PhotosUI AuthenticationServices UniformTypeIdentifiers CoreLocation UserNotifications AVFoundation CallKit AudioToolbox CoreMedia CoreText
ZaloLiquidGlass_LIBRARIES = z
ZaloLiquidGlass_USE_SUBSTRATE = 0
ZaloLiquidGlass_LOGOS_DEFAULT_GENERATOR = internal

include $(THEOS_MAKE_PATH)/tweak.mk
