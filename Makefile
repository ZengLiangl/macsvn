ARCH ?= $(shell uname -m)
SDK := $(shell xcrun --show-sdk-path)
TARGET := $(ARCH)-apple-macosx13.0
VERSION := $(shell cat VERSION | tr -d ' \n')
BUILD_NUMBER ?= $(shell git rev-list --count HEAD 2>/dev/null || echo 1)

APP := build/macsvn.app
APPEX := $(APP)/Contents/PlugIns/FinderSync.appex

# debug 或 release；`make release` / `make dmg` 自动使用 release 优化
BUILD_CONFIG ?= debug
ifeq ($(BUILD_CONFIG),release)
SWIFT_FLAGS := -O -whole-module-optimization
else
SWIFT_FLAGS := -g -Onone
endif

SWIFTC := xcrun swiftc -sdk $(SDK) -target $(TARGET) $(SWIFT_FLAGS)

APP_SRC := $(wildcard Sources/App/*.swift) $(wildcard Sources/SvnCore/*.swift)
EXT_SRC := Sources/FinderSync/FinderSync.swift $(wildcard Sources/SvnCore/*.swift)

# 默认 ad-hoc。有 Apple 开发证书时：
#   make release IDENTITY="Developer ID Application: Your Name (TEAMID)"
# 或 export MACSVN_SIGN_IDENTITY，install.sh 与 build-dmg.sh 会自动读取。
IDENTITY ?= -

.PHONY: all release dmg install uninstall clean test verify

all: $(APP)/Contents/MacOS/macsvn

release:
	$(MAKE) BUILD_CONFIG=release IDENTITY="$(IDENTITY)" clean-app all

dmg:
	./scripts/build-dmg.sh

install:
	./scripts/install.sh

uninstall:
	./scripts/uninstall.sh

clean-app:
	rm -rf $(APP)

$(APP)/Contents/MacOS/macsvn: $(APP_SRC) $(EXT_SRC) Config/App-Info.plist Config/Finder-Info.plist Config/App.entitlements Config/FinderSync.entitlements VERSION
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources $(APPEX)/Contents/MacOS $(APPEX)/Contents/Resources
	$(SWIFTC) -framework AppKit -framework CoreServices -framework Security -o $(APP)/Contents/MacOS/macsvn $(APP_SRC)
	# 扩展必须链接成 MH_EXECUTE 并把入口点设成 NSExtensionMain。
	# 用 -bundle 生成的是 MH_BUNDLE，codesign 不会把 entitlements 写进这类文件，
	# 于是 app-sandbox 丢失，pkd 会以 "plug-ins must be sandboxed" 拒绝登记。
	$(SWIFTC) -parse-as-library \
		-Xlinker -e -Xlinker _NSExtensionMain \
		-module-name MacsvnFinder \
		-framework AppKit -framework FinderSync -framework CoreServices -framework Foundation \
		-o $(APPEX)/Contents/MacOS/FinderSync $(EXT_SRC)
	cp Config/App-Info.plist $(APP)/Contents/Info.plist
	cp Config/Finder-Info.plist $(APPEX)/Contents/Info.plist
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" $(APP)/Contents/Info.plist
	/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(BUILD_NUMBER)" $(APP)/Contents/Info.plist
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" $(APPEX)/Contents/Info.plist
	/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(BUILD_NUMBER)" $(APPEX)/Contents/Info.plist
	cp Config/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	cp Config/AppIcon.icns $(APPEX)/Contents/Resources/AppIcon.icns
	@if [ "$(IDENTITY)" = "-" ]; then \
		codesign --force --sign "-" --entitlements Config/FinderSync.entitlements $(APPEX); \
		codesign --force --sign "-" --entitlements Config/App.entitlements $(APP); \
	else \
		codesign --force --options runtime --timestamp --sign "$(IDENTITY)" --entitlements Config/FinderSync.entitlements $(APPEX); \
		codesign --force --options runtime --timestamp --sign "$(IDENTITY)" --entitlements Config/App.entitlements $(APP); \
	fi
	$(MAKE) verify

# 构建自检：确认沙盒 entitlement 真的进了扩展，且整包签名完整。
verify:
	@printf '=== 版本信息 ===\n'
	@printf 'macsvn %s (build %s, %s)\n' "$(VERSION)" "$(BUILD_NUMBER)" "$(ARCH)"
	@printf '=== 扩展类型 ===\n'; file $(APPEX)/Contents/MacOS/FinderSync
	@printf '=== 扩展 entitlements ===\n'
	@codesign -d --entitlements :- $(APPEX) 2>/dev/null | grep -q 'com.apple.security.app-sandbox' \
		&& echo 'app-sandbox: 已写入' \
		|| (echo '错误：扩展缺少 app-sandbox entitlement，pkd 会拒绝登记。' && exit 1)
	@codesign --verify --deep --strict $(APP) && echo 'codesign: 校验通过'

test:
	swift run --build-system native CoreChecks

clean:
	rm -rf build dist .build
