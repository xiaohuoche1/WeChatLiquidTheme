export TARGET := iphone:clang:16.5:15.0
export ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = WeChatLiquidTheme

WeChatLiquidTheme_FILES = Tweak.x $(wildcard Glass/*.m) $(wildcard Hooks/*.x)
WeChatLiquidTheme_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-variable -Wno-unused-function -Wno-unused-but-set-variable
WeChatLiquidTheme_FRAMEWORKS = UIKit QuartzCore CoreGraphics CoreText
ifeq ($(THEOS_PACKAGE_SCHEME),roothide)
WeChatLiquidTheme_LIBRARIES += roothide
endif

include $(THEOS)/makefiles/tweak.mk

SUBPROJECTS += WeChatLiquidThemePrefs
include $(THEOS_MAKE_PATH)/aggregate.mk
