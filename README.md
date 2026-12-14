# Antenna for Pinnacle PCTV Hybrid Pro 330e

Watch free-to-air DVB-T television and listen to digital radio on macOS and Windows. Antenna scans the Italian terrestrial frequency plan, saves channel numbers and favorites, and plays broadcasts from your antenna through libVLC. Once setup is complete, you can watch offline.

**[Download for Mac](https://github.com/fedeinfe/Antenna/releases/latest/download/Antenna-macOS-universal.zip)** · **[Download for Windows](https://github.com/fedeinfe/Antenna/releases/latest/download/Antenna-Windows-x64.zip)** · [Release notes and checksums](https://github.com/fedeinfe/Antenna/releases/latest)

## Will my tuner work?

**Antenna supports only the Pinnacle PCTV Hybrid Pro 330e with USB ID `2304:0226`.** The [USB backend](driver/tuner.c) opens this exact vendor and product ID. It ignores devices with other IDs. Other Pinnacle models and tuners from other brands have not been tested and are unsupported. The brand of your TV antenna does not determine compatibility.

| What to check | Required hardware |
| --- | --- |
| USB tuner brand | Pinnacle |
| Model | PCTV Hybrid Pro 330e |
| USB vendor ID | `0x2304` |
| USB product ID | `0x0226` |
| Broadcast signal | Free-to-air DVB-T |

On Mac, select the tuner in **System Information → USB** and check both IDs. On Windows, open **Device Manager → Properties → Details → Hardware Ids** and look for `USB\VID_2304&PID_0226`. The [Linux EM28xx device list](https://docs.kernel.org/admin-guide/media/em28xx-cardlist.html) also identifies this ID as the Pinnacle Hybrid Pro (330e).

Antenna is an independent open-source project. It does not support DVB-T2-only broadcasts, encrypted channels, analog TV or HbbTV.

## macOS 14 or later

1. Extract **Antenna-macOS-universal.zip** and drag **Antenna.app** into Applications. The same download contains Apple Silicon and Intel builds.
2. Open **Antenna**. The app is ad hoc signed and has not been notarized by Apple. If macOS blocks it and you trust the download, see [Apple’s guide to opening apps](https://support.apple.com/en-us/102445) for **Open Anyway** under **System Settings → Privacy & Security**.
3. Connect the antenna to the PCTV 330e and plug the tuner into the Mac. Allow the USB accessory if prompted. No system extension is required.
4. Click **Scan for Channels**, then **Download and Continue**. On first use, Antenna downloads three firmware files from LibreELEC on GitHub and VLC 3.0.24 components from VideoLAN (up to 65 MB). It checks each download against its SHA-256 digest. Starting VLC for the first time may take a few minutes.
5. Select a channel to watch or listen. Use **⌘F** to search, **⌘D** to toggle a favorite, **⌘M** to mute or unmute and **⌘Return** for full screen.

Antenna stores channels and downloaded components in `~/Library/Application Support/Antenna`. Upgrades reuse your existing channel list and favorites.

## Windows 10 and 11 x64

1. Extract all files from **Antenna-Windows-x64.zip** into one folder. The portable app is unsigned. It requires .NET Framework 4.8 and [64-bit VLC 3 for Windows](https://www.videolan.org/vlc/download-windows.html) installed with the VideoLAN installer.
2. Connect your antenna to the PCTV 330e and plug it into a USB 2.0 or faster port. USB interface 0 must use **WinUSB**.
3. Run **Antenna.exe**, click **Scan for Channels** and confirm the firmware download. Antenna verifies each file with SHA-256 before use.
4. Select a channel or enter its name or number and press **Enter**. Use **Page Up** and **Page Down** to change channels, **Ctrl+F** to search, **Ctrl+M** to mute or unmute, **F11** for full screen and **Esc** to return to the window.

### Windows driver setup

Check the hardware ID and current driver in Device Manager. If WinUSB is already active, close any other TV apps. If another driver is active, record its name before changing it. Replacing it may stop the original Pinnacle software from working.

Antenna does not change drivers. To associate WinUSB with the tuner, open [Zadig](https://zadig.akeo.ie/), choose **Options → List All Devices** and select the **PCTV 330e** with ID **2304 0226**, interface 0 if listed. **Stop if the ID differs.** After verifying the device, select **WinUSB** and install the driver. To use the original software again, restore or reinstall its driver in Device Manager. See the [libusb Windows guide](https://github.com/libusb/libusb/wiki/Windows).

### Windows data and offline setup

Antenna saves channels and favorites in `%LOCALAPPDATA%\Antenna`. To prepare a computer for offline use, install VLC and copy the three files listed in [fw/SHA256SUMS](fw/SHA256SUMS) into the `firmware` subfolder. Click **Firmware** to verify them.

## Reception and testing

- The Italian scan covers 28 UHF frequencies (channels 21–48) and eight VHF frequencies (5–12). It takes about two minutes. Canceling a scan or finding no channels leaves the previous list intact.
- Antenna groups alternate frequencies with the same channel name, number and service ID. A station may appear under several numbers. Switching channels can take a few seconds.
- Live reception with a physical Pinnacle 330e has been tested on Apple Silicon. The universal build has been tested with a synthetic MPEG-TS stream on Apple Silicon. The Intel build has not been run on an Intel Mac.
- Windows support is experimental. Automated tests cover the interface, channel parsing and audio/video decoding with a synthetic stream. Physical USB reception on Windows is unverified.

## Build and test on Mac

Install Apple’s Command Line Tools and run `./bootstrap.sh`. The script downloads libusb and VLC for its headers, verifies the downloads, builds the universal app and signs it locally. Find the app in `build/universal/Antenna.app` and the ZIP in `build/release/Antenna-macOS-universal.zip`.

To test playback without a tuner, install FFmpeg and run the following commands after building. The test downloads firmware and player components into a separate directory and plays a synthetic broadcast.

```sh
ffmpeg -v error -y -f lavfi -i testsrc2=s=320x240:r=25 -f lavfi -i sine=frequency=600 -t 7 -c:v mpeg2video -c:a mp2 -f mpegts build/test.ts
clang -Wall -O2 -fobjc-arc -framework Cocoa -Ibuild/VLC.app/Contents/MacOS/include tests/mac.m -o build/mac-test
build/mac-test "$PWD/build/test-cache" build/test.ts
ANTENNA_FW="$PWD/build/test-cache/firmware" build/universal/tuner --check-firmware
```

## Build and test on Windows

Install Visual Studio Build Tools with the .NET Framework desktop tools. Make sure MinGW-w64 GCC for x64, 7-Zip and curl are on your PATH. From the project directory in PowerShell, run

```powershell
./windows/build.ps1 -Test
```

The output is `build/Antenna-Windows-x64.zip`. Omit `-Test` to skip tests. The test suite checks firmware handling, generates an MPEG-TS stream with FFmpeg, reads DVB tables, verifies channel grouping, opens WinForms and tests audio and video decoding with libVLC. See [Windows builds on GitHub Actions](https://github.com/fedeinfe/Antenna/actions/workflows/windows.yml).

## Source and licensing

- [driver](driver) contains the shared C USB backend, the adapted Linux DRXD driver and the PAT/PMT/SDT/NIT parser.
- [app](app) contains the macOS AppKit interface. [windows](windows) contains the WinForms interface and Windows firmware loader.
- Antenna is released under the [GNU General Public License version 2 only](LICENSE). See [NOTICE.txt](NOTICE.txt) for dependencies and credits. Third-party firmware binaries are excluded from the repository and both release archives.
