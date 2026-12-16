APP := build/Vyvanse.app
CONTENTS := $(APP)/Contents
SOURCES := $(wildcard Sources/*.swift)
MAC_TARGET := $(shell uname -m)-apple-macosx13.0

.PHONY: app run install test package release test-release

app:
	@test "$$(uname -s)" = Darwin || { echo "Building Vyvanse requires macOS and Xcode Command Line Tools."; exit 1; }
	mkdir -p $(CONTENTS)/MacOS $(CONTENTS)/Resources
	xcrun swiftc -O -parse-as-library -target $(MAC_TARGET) -framework IOKit $(SOURCES) -o $(CONTENTS)/MacOS/Vyvanse
	plutil -lint Info.plist
	cp Info.plist $(CONTENTS)/
	cp assets/AppIcon.icns $(CONTENTS)/Resources/
	cp UpdateKey.txt Scripts/update.sh $(CONTENTS)/Resources/
	codesign --force --sign - $(APP)
	codesign --verify --strict $(APP)

run: app
	open $(APP)

install: app
	mkdir -p "$(HOME)/Applications"
	ditto $(APP) "$(HOME)/Applications/Vyvanse.app"
	open "$(HOME)/Applications/Vyvanse.app"

test:
	mkdir -p build
	swiftc -parse $(SOURCES)
	swiftc -parse-as-library Sources/Session.swift Tests/SessionTests.swift -o build/SessionTests
	./build/SessionTests
ifeq ($(shell uname -s),Darwin)
	swiftc -parse-as-library -target $(MAC_TARGET) Sources/UpdateRelease.swift Tests/UpdateReleaseTests.swift -o build/UpdateReleaseTests
	./build/UpdateReleaseTests
endif

package:
	python3 Scripts/release.py "$(VERSION)"

release:
	python3 Scripts/release.py "$(VERSION)" --publish

test-release:
	python3 Tests/ReleaseTests.py
