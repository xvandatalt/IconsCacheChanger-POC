APP_NAME := IconsCacheChanger
BUNDLE_DIR := build/Payload/$(APP_NAME).app
SDK_PATH := $(shell xcrun --sdk iphoneos --show-sdk-path)
SOURCES := $(wildcard src/*.m)

.PHONY: all clean ipa

all: ipa

ipa:
	@rm -rf build
	@mkdir -p $(BUNDLE_DIR)
	xcrun --sdk iphoneos clang \
		-arch arm64 \
		-isysroot "$(SDK_PATH)" \
		-miphoneos-version-min=14.0 \
		-fobjc-arc \
		-O2 -Wall \
		-framework UIKit \
		-framework Foundation \
		-framework CoreGraphics \
		-framework QuartzCore \
		-framework PhotosUI \
		$(SOURCES) \
		-o "$(BUNDLE_DIR)/$(APP_NAME)"
	cp Info.plist "$(BUNDLE_DIR)/Info.plist"
	ldid -Sentitlements.plist "$(BUNDLE_DIR)/$(APP_NAME)"
	cd build && zip -qr "$(APP_NAME)-POC.ipa" Payload
	cp "build/$(APP_NAME)-POC.ipa" "build/$(APP_NAME)-POC.tipa"
	@echo "Built build/$(APP_NAME)-POC.ipa and build/$(APP_NAME)-POC.tipa"

clean:
	rm -rf build
