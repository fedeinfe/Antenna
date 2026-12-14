USB=build/libusb-1.0.29/libusb
CFLAGS=-O2 -g -Wall -I$(USB) -Ibuild
build/tuner: driver/*.c driver/*.h build/firmware.h
	clang $(CFLAGS) driver/*.c $(USB)/.libs/libusb-1.0.a -framework CoreFoundation -framework IOKit -framework Security -o $@
build/firmware.h: fw/*.fw
	xxd -i fw/drxd-a2-1.1.fw >$@
	xxd -i fw/drxd-b1-1.1.fw >>$@
	xxd -i fw/xc3028-v27.fw >>$@

VLC=build/VLC.app/Contents/MacOS
APP=build/Antenna.app/Contents
build/Antenna.icns: app/Icon.swift
	swift app/Icon.swift
	iconutil -c icns build/Antenna.iconset
$(APP)/Frameworks/libvlc.dylib:
	mkdir -p $(APP)/Frameworks
	ditto $(VLC)/lib $(APP)/Frameworks
	ditto $(VLC)/plugins $(APP)/Frameworks/plugins
app: build/tuner $(APP)/Frameworks/libvlc.dylib build/Antenna.icns
	mkdir -p $(APP)/MacOS $(APP)/Resources
	cp app/Info.plist $(APP)/
	cp build/Antenna.icns LICENSE NOTICE.txt $(APP)/Resources/
	cp build/libusb-1.0.29/COPYING $(APP)/Resources/COPYING.libusb
	cp build/tuner $(APP)/MacOS/
	clang -O2 -Wall -fobjc-arc -framework Cocoa -framework QuartzCore -I$(VLC)/include -L$(APP)/Frameworks -Wl,-rpath,@executable_path/../Frameworks -lvlc app/main.m -o $(APP)/MacOS/Antenna
	codesign --force --sign - $(APP)/MacOS/tuner
	codesign --force --sign - build/Antenna.app
.PHONY: app
