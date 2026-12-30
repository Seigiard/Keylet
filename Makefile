APP = build/Keylet.app
BIN = $(APP)/Contents/MacOS/Keylet
SOURCES = App.swift Configuration.swift Devices.swift Keyboard.swift Monitor.swift SettingsView.swift main.swift
SWIFT = xcrun swiftc -target $(shell uname -m)-apple-macosx13.0 -warnings-as-errors

.PHONY: all test install
all: $(BIN)
	codesign --verify --strict $(APP)

OXIPNG ?= $(firstword $(shell command -v oxipng) $(wildcard /Applications/ImageOptim.app/Contents/Frameworks/ImageOptimGPL.framework/Resources/oxipng))

build/Keylet.icns: Icon.swift Makefile
	mkdir -p build
	OXIPNG="$(OXIPNG)" xcrun swift Icon.swift

$(BIN): $(SOURCES) Info.plist Makefile build/Keylet.icns
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp build/Keylet.icns $(APP)/Contents/Resources/
	plutil -lint Info.plist
	cp Info.plist $(APP)/Contents/
	$(SWIFT) -O -whole-module-optimization $(SOURCES) -o $(BIN)
	codesign --force --sign - $(APP)

test: all
	$(SWIFT) Configuration.swift Keyboard.swift Devices.swift Monitor.swift Tests/main.swift -o build/check
	build/check
	$(BIN) --check

install: all
	mkdir -p "$(HOME)/Applications"
	ditto $(APP) "$(HOME)/Applications/Keylet.app"
	codesign --verify --strict "$(HOME)/Applications/Keylet.app"

.PHONY: universal release publish
universal: test
	$(SWIFT) -O -whole-module-optimization $(SOURCES) -o build/native
	xcrun swiftc -target $(if $(filter arm64,$(shell uname -m)),x86_64,arm64)-apple-macosx13.0 -warnings-as-errors -O -whole-module-optimization $(SOURCES) -o build/other
	xcrun lipo -create build/native build/other -output $(BIN)
	xcrun lipo $(BIN) -verify_arch arm64 x86_64
	codesign --force --sign - $(APP)
	codesign --verify --strict --all-architectures $(APP)
	$(BIN) --check

release: universal
	rm -f build/Keylet.zip build/Keylet.zip.sha256
	./scripts/sign-release $(APP)
	ditto -c -k --keepParent $(APP) build/Keylet.zip
	cd build && shasum -a 256 Keylet.zip > Keylet.zip.sha256

publish: release
	test -z "$$(git status --porcelain)"
	test "$$(git rev-parse HEAD)" = "$$(git ls-remote origin refs/heads/main | cut -f1)"
	version=$$(plutil -extract CFBundleShortVersionString raw $(APP)/Contents/Info.plist); \
	gh release create "v$$version" build/Keylet.zip build/Keylet.zip.sha256 \
	    --target "$$(git rev-parse HEAD)" --title "Keylet $$version" --notes-file RELEASE.md
