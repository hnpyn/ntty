# ntty — n's teletype. Minimal macOS terminal on libghostty.

DIST    := dist/ntty.app
APPDIR  := $(HOME)/Applications
SHARE   := vendor/ghostty/zig-out/share
ICONSET_DIR := $(shell mktemp -d)
ICONSET     := $(ICONSET_DIR)/ntty.iconset

.PHONY: release bundle install run clean vendor

release:
	swift build -c release

# --- icon ---------------------------------------------------------------

assets/icon_1024.png: assets/icongen.swift
	swift assets/icongen.swift $@

assets/ntty.icns: assets/icon_1024.png
	mkdir -p $(ICONSET)
	sips -z 16 16     $< --out $(ICONSET)/icon_16x16.png
	sips -z 32 32     $< --out $(ICONSET)/icon_16x16@2x.png
	sips -z 32 32     $< --out $(ICONSET)/icon_32x32.png
	sips -z 64 64     $< --out $(ICONSET)/icon_32x32@2x.png
	sips -z 128 128   $< --out $(ICONSET)/icon_128x128.png
	sips -z 256 256   $< --out $(ICONSET)/icon_128x128@2x.png
	sips -z 256 256   $< --out $(ICONSET)/icon_256x256.png
	sips -z 512 512   $< --out $(ICONSET)/icon_256x256@2x.png
	sips -z 512 512   $< --out $(ICONSET)/icon_512x512.png
	cp $< $(ICONSET)/icon_512x512@2x.png
	iconutil -c icns $(ICONSET) -o $@
	rm -rf $(ICONSET_DIR)

# --- bundle -------------------------------------------------------------

bundle: release assets/ntty.icns
	rm -rf $(DIST)
	mkdir -p $(DIST)/Contents/MacOS $(DIST)/Contents/Resources
	cp .build/release/ntty $(DIST)/Contents/MacOS/ntty
	cp assets/Info.plist $(DIST)/Contents/Info.plist
	cp assets/ntty.icns $(DIST)/Contents/Resources/ntty.icns
	cp -R $(SHARE)/ghostty $(DIST)/Contents/Resources/ghostty
	cp -R $(SHARE)/terminfo $(DIST)/Contents/Resources/terminfo
	codesign --force --sign - $(DIST)

install: bundle
	mkdir -p $(APPDIR)
	rm -rf $(APPDIR)/ntty.app
	ditto $(DIST) $(APPDIR)/ntty.app
	@echo "installed to $(APPDIR)/ntty.app"

run: bundle
	open $(DIST)

clean:
	rm -rf .build dist

# Rebuild the vendored libghostty (see vendor/ patches, marked NTTY PATCH).
# zig build exits non-zero on CLT-only machines because the xcframework
# packaging step fails; the static lib itself is built fine, so fall back
# to asserting the artifact.
vendor:
	cd vendor/ghostty && rm -f zig-out/lib/libghostty.a && \
		env -u http_proxy -u https_proxy -u all_proxy \
		zig build -Demit-xcframework -Dxcframework-target=native \
		-Demit-macos-app=false -Doptimize=ReleaseFast \
		|| test -f zig-out/lib/libghostty.a
	@test -f vendor/ghostty/zig-out/lib/libghostty.a && echo "libghostty.a OK"
