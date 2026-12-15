TARGET := iphone:clang:latest:14.0
ARCHS = arm64
FINALPACKAGE = 1

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = IconsCacheChanger

IconsCacheChanger_FILES = $(wildcard src/*.m)
IconsCacheChanger_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore PhotosUI
IconsCacheChanger_CFLAGS = -fobjc-arc -O2 -Wall
IconsCacheChanger_CODESIGN_FLAGS = -Sentitlements.plist
IconsCacheChanger_INSTALL_PATH = /Applications

include $(THEOS_MAKE_PATH)/application.mk

tipa: stage
	@rm -rf build
	@mkdir -p build/Payload
	@cp -R "$(THEOS_STAGING_DIR)/Applications/$(APPLICATION_NAME).app" build/Payload/
	@cd build && zip -qr "$(APPLICATION_NAME)-POC.ipa" Payload
	@cp "build/$(APPLICATION_NAME)-POC.ipa" "build/$(APPLICATION_NAME)-POC.tipa"
	@echo "Built build/$(APPLICATION_NAME)-POC.ipa and build/$(APPLICATION_NAME)-POC.tipa"
