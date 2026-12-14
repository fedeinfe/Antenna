export MACOSX_DEPLOYMENT_TARGET=14.0
USB=build/mac-universal/libusb-1.0.29/libusb
FLAGS=-O2 -Wall -arch arm64 -arch x86_64 -Werror=unguarded-availability-new
VLC=build/VLC.app/Contents/MacOS
OUT=build/universal
APP=$(OUT)/Antenna.app/Contents

.PHONY: app mac-zip
app: $(OUT)/tuner build/Antenna.icns
	mkdir -p $(APP)/MacOS $(APP)/Resources
	cp app/Info.plist $(APP)/
	cp build/Antenna.icns LICENSE NOTICE.txt build/libusb.tar.bz2 $(APP)/Resources/
	cp $(USB)/../COPYING $(APP)/Resources/COPYING.libusb
	cp $(OUT)/tuner $(APP)/MacOS/
	clang $(FLAGS) -fobjc-arc -framework Cocoa -framework QuartzCore -I$(VLC)/include app/main.m -o $(APP)/MacOS/Antenna
	codesign --force --sign - $(APP)/MacOS/tuner
	codesign --force --sign - $(OUT)/Antenna.app
	codesign -v --deep --strict $(OUT)/Antenna.app

$(OUT)/tuner: driver/*.c driver/*.h app/firmware.h $(USB)/.libs/libusb-1.0.a
	mkdir -p $(OUT)
	clang $(FLAGS) -I$(USB) driver/*.c $(USB)/.libs/libusb-1.0.a -framework CoreFoundation -framework IOKit -framework Security -o $@

build/Antenna.icns: app/Icon.swift
	swift app/Icon.swift
	iconutil -c icns build/Antenna.iconset

mac-zip: app
	mkdir -p build/release
	ditto -c -k --keepParent --norsrc --noextattr $(OUT)/Antenna.app build/release/Antenna-macOS-universal.zip
