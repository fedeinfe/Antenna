// SPDX-License-Identifier: GPL-2.0-only
// PCTV 330e userspace USB backend, based on Linux em28xx and xc2028.
#include "drxd.h"
#ifdef _WIN32
#include "../windows/platform.h"
#else
#include "../app/firmware.h"
#endif
#include "libusb.h"
#include "scan.h"
#include <signal.h>
#include <time.h>
static libusb_device_handle *usb;
static int packet, alt;
static volatile sig_atomic_t stopped;
static void stop(int s) { stopped = 1; }
#ifndef _WIN32
static double now(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9; }
static bool stop_requested(void) { return false; }
#endif
static void fail(const char *msg) {
    fprintf(stderr, "ERROR %s\n", msg);
    exit(1);
}
int request_firmware(const struct firmware **out, const char *name, struct device *d) {
    static const struct firmware a = {fw_drxd_a2_1_1_fw, sizeof fw_drxd_a2_1_1_fw},
                                 b = {fw_drxd_b1_1_1_fw, sizeof fw_drxd_b1_1_1_fw};
    *out = strstr(name, "a2") ? &a : &b;
    return 0;
}
void release_firmware(const struct firmware *f) {}
static void ctrl(int read, int request, int index, u8 *buf, int n) {
    int rc = libusb_control_transfer(usb, read ? 0xc0 : 0x40, request, 0, index, buf, n, 1000);
    if (rc != n) {
        fprintf(stderr, "USB %d/%02x: %s (%d)\n", request, index, libusb_error_name(rc), rc);
        fail("USB connection lost. Reconnect the tuner and try again.");
    }
}
static int reg(int index) {
    u8 b;
    ctrl(1, 0, index, &b, 1);
    return b;
}
static void wr(int index, u8 value) { ctrl(0, 0, index, &value, 1); }
static void mask(int index, int value, int bits) { wr(index, (reg(index) & ~bits) | (value & bits)); }
int i2c_transfer(struct i2c_adapter *a, struct i2c_msg *m, int n) {
    for (int i = 0; i < n; i++, m++) {
        if (m->len < 1 || m->len > 64)
            return -1;
        ctrl(m->flags & 1, i == n - 1 ? 2 : 3, m->addr << 1, m->buf, m->len);
        int s = reg(5);
        for (int j = 0; s && s != 16 && j < 10; j++) {
            msleep(5);
            s = reg(5);
        }
        if (s) {
            fprintf(stderr, "I2C %02x, status %02x\n", m->addr, s);
            return -1;
        }
    }
    return n;
}
static void digital(void) {
    wr(0x48, 0);
    wr(0x12, 0x37);
    msleep(10);
}
static void reset_xc(void) {
    digital();
    for (int i = 0; i < 3; i++) {
        mask(8, i == 1 ? 0 : 16, 16);
        msleep(10);
    }
}
static void xc(u8 *data, int n) {
    struct i2c_msg msg = {0x61, 0, n, data};
    if (i2c_transfer(NULL, &msg, 1) < 0)
        fail("The tuner is not responding. Reconnect the PCTV 330e.");
}
static int xc_read(u8 r) {
    u8 cmd[] = {0, r}, data[2];
    struct i2c_msg msgs[] = {{0x61, 0, 2, cmd}, {0x61, 1, 2, data}};
    if (i2c_transfer(NULL, msgs, 2) < 0)
        return -1;
    return data[0] * 256 + data[1];
}
// Only the verified v2.7 firmware is accepted. Its table stores little-endian lengths.
static void xc_load(int kind) {
    u8 *p = fw_xc3028_v27_fw + 36, *end = fw_xc3028_v27_fw + sizeof fw_xc3028_v27_fw;
    while (end - p >= 16) {
        u32 type, len;
        memcpy(&type, p, 4);
        p += 12;
        if (type & (1u << 30))
            p += 2;
        if (end - p < 4)
            break;
        memcpy(&len, p, 4);
        p += 4;
        if (len > end - p)
            break;
        if (type != kind) {
            p += len;
            continue;
        }
        end = p + len;
        while (end - p >= 2) {
            unsigned n = p[0] + 256 * p[1];
            p += 2;
            if (n == 65535)
                return;
            if (!n) {
                reset_xc();
                continue;
            }
            if (n == 0xff00)
                continue;
            if (n & 32768) {
                msleep(n & 32767);
                continue;
            }
            if (n > end - p)
                fail("Invalid XC3028 firmware block.");
            u8 buf[64];
            buf[0] = *p++;
            n--;
            while (n) {
                int count = n > 63 ? 63 : n;
                memcpy(buf + 1, p, count);
                xc(buf, count + 1);
                p += count;
                n -= count;
            }
        }
        return;
    }
    fail("Missing XC3028 firmware.");
}
static int tune(FE *fe) {
    static int loaded;
    int bw = fe->dtv_property_cache.bandwidth_hz;
    if (loaded != bw) {
        reset_xc();
        xc_load(7);
        xc_load(bw == 8000000 ? 0x208 : 0x88);
        int v = xc_read(4), model = xc_read(8);
        fprintf(stderr, "Xceive %d fw %04x\n", model, v);
        if ((v & 255) != 0x27)
            fail("Could not start the XC3028 firmware.");
        loaded = bw;
    }
    unsigned div = (fe->dtv_property_cache.frequency - 2750000 + 7812) / 15625;
    xc((u8[]){0x80, 2, 0, 0}, 4);
    msleep(10);
    xc((u8[]){div >> 24, div >> 16, div >> 8, div}, 4);
    msleep(100);
    return 0;
}
static void close_usb(void) {
    if (usb) {
        libusb_release_interface(usb, 0);
        libusb_close(usb);
    }
    libusb_exit(NULL);
}
static FE *setup(void) {
    if (libusb_init(NULL))
        fail("USB is unavailable.");
    usb = libusb_open_device_with_vid_pid(NULL, 0x2304, 0x0226);
    if (!usb) {
#ifdef _WIN32
        fail("Cannot access the Pinnacle PCTV Hybrid Pro 330e. Check USB ID 2304:0226 and the WinUSB driver.");
#else
        fail("Connect the Pinnacle PCTV Hybrid Pro 330e (USB 2304:0226) and allow USB access.");
#endif
    }
    if (libusb_claim_interface(usb, 0))
        fail("The PCTV 330e is busy. Close other TV apps and try again.");
    atexit(close_usb);
    struct libusb_config_descriptor *cfg;
    if (libusb_get_active_config_descriptor(libusb_get_device(usb), &cfg))
        fail("Could not read the USB configuration.");
    const struct libusb_interface *it = cfg->interface;
    for (int i = 0; i < it->num_altsetting; i++) {
        const struct libusb_interface_descriptor *a = &it->altsetting[i];
        for (int j = 0; j < a->bNumEndpoints; j++) {
            const struct libusb_endpoint_descriptor *e = &a->endpoint[j];
            int size = (e->wMaxPacketSize & 2047) * (1 + ((e->wMaxPacketSize >> 11) & 3));
            if (e->bEndpointAddress == 0x84 && size > packet) {
                packet = size;
                alt = a->bAlternateSetting;
            }
        }
    }
    libusb_free_config_descriptor(cfg);
    fprintf(stderr, "em28xx chip %02x, alt %d, packet %d, GPIO %02x/%02x\n", reg(10), alt, packet, reg(8),
            reg(4));
    if (!packet || libusb_set_interface_alt_setting(usb, 0, alt))
        fail("Insufficient USB bandwidth. Try another port.");
    wr(15, 0x27);
    wr(6, 0x40);
    msleep(50);
    digital();
    mask(8, 0x2e, 0xef);
    msleep(10);
    mask(4, 0x0c, 15);
    msleep(10);
    reset_xc();
    const struct drxd_config config = {.demod_address = 0x70,
                                       .demod_revision = 0xa2,
                                       .clock = 12000,
                                       .insert_rs_byte = 1,
                                       .IF = 42800000,
                                       .disable_i2c_gate_ctrl = 1};
    FE *fe = drxd_attach(&config, NULL, NULL, NULL);
    if (!fe || fe->ops.init(fe))
        fail("Could not start the DRXD demodulator. Unplug the PCTV 330e and reconnect it.");
    fe->ops.tuner_ops.set_params = tune;
    return fe;
}
static int lock(FE *fe, int khz) {
    fe->dtv_property_cache = (struct dtv_frontend_properties){
        .frequency = khz * 1000, .bandwidth_hz = khz < 470000 ? 7000000 : 8000000};
    if (fe->ops.set_frontend(fe))
        fail("Tuning failed.");
    double start = now();
    enum fe_status st = 0;
    u16 level = 0;
    do {
        msleep(75);
        fe->ops.read_status(fe, &st);
        if (stop_requested()) stopped = 1;
        if (st & FE_HAS_LOCK)
            break;
    } while (!stopped && now() - start < 1.6);
    fe->ops.read_signal_strength(fe, &level);
    fprintf(stderr, "FREQ %d %d %d %.2fs\n", khz, st, level, now() - start);
    return st & FE_HAS_LOCK;
}
#define FRAMES 128
#define BUFFERS 12
static int active, draining, errors;
static unsigned long bytes;
static int scanning;
static double firstGood;
static void consume(u8 *p, int n) {
    if (!scanning && now() < firstGood)
        return;
    for (; n >= 188; n -= 188, p += 188) {
        if (*p != 71)
            continue;
        if (scanning)
            scan_packet(p);
        else if (fwrite(p, 1, 188, stdout) != 188) {
            stopped = 1;
            return;
        }
    }
}
static void LIBUSB_CALL received(struct libusb_transfer *t) {
    active--;
    if (draining)
        return;
    if (t->status == LIBUSB_TRANSFER_NO_DEVICE) {
        stopped = 1;
        return;
    }
    for (int j = 0; j < t->num_iso_packets; j++) {
        struct libusb_iso_packet_descriptor *d = t->iso_packet_desc + j;
        if (d->status)
            errors++;
        if (d->actual_length > 0 && d->actual_length <= packet) {
            consume(t->buffer + packet * j, d->actual_length);
            bytes += d->actual_length;
        }
    }
    if (!stopped) {
        // WinUSB overwrites the requested lengths while reporting short packets.
        libusb_set_iso_packet_lengths(t, packet);
        if (!libusb_submit_transfer(t))
            active++;
        else
            errors++;
    }
}
static void events(void) {
    struct timeval timeout = {0, 50000};
    int rc = libusb_handle_events_timeout(NULL, &timeout);
    if (rc < 0 && rc != LIBUSB_ERROR_INTERRUPTED)
        fail("USB read error.");
}
static void capture(double duration) {
    struct libusb_transfer *queue[BUFFERS];
    active = draining = errors = 0;
    bytes = 0;
    firstGood = now() + 0.48;
    mask(12, 16, 16);
    digital();
    for (int i = 0; i < BUFFERS; i++) {
        struct libusb_transfer *t = queue[i] = libusb_alloc_transfer(FRAMES);
        libusb_fill_iso_transfer(t, usb, 0x84, malloc(packet * FRAMES), packet * FRAMES, FRAMES, received,
                                 NULL, 0);
        libusb_set_iso_packet_lengths(t, packet);
        t->flags = LIBUSB_TRANSFER_FREE_BUFFER;
        int rc = libusb_submit_transfer(t);
        if (rc) {
            fprintf(stderr, "ISO %s\n", libusb_error_name(rc));
            fail("Could not start the USB stream.");
        }
        active++;
    }
    double start = now();
    while (active && !stopped && now() - start < duration) {
        events();
        if (stop_requested()) stopped = 1;
        if (scanning && now() - start > 2.65 && scan_ready())
            break;
    }
    draining = 1;
    while (active)
        events();
    for (int i = 0; i < BUFFERS; i++)
        libusb_free_transfer(queue[i]);
    mask(12, 0, 16);
    wr(0x12, 0x27);
    fprintf(stderr, "TS %lu bytes, errors %d\n", bytes, errors);
}
int main(int argc, char **argv) {
    signal(SIGTERM, stop);
    signal(SIGINT, stop);
#ifdef _WIN32
    _setmode(_fileno(stdout), _O_BINARY);
    _setmode(_fileno(stderr), _O_BINARY);
    setvbuf(stderr, NULL, _IONBF, 0);
    setvbuf(stdout, NULL, _IOFBF, 188 * 128);
    if (!load_images()) fail("Missing or invalid firmware. Click Firmware in Antenna.");
    if (argc == 2 && !strcmp(argv[1], "--check-firmware")) return 0;
#else
    signal(SIGPIPE, SIG_IGN);
    if (!load_images(getenv("ANTENNA_FW"))) fail("Missing or invalid firmware. Restart Antenna.");
    if (argc == 2 && !strcmp(argv[1], "--check-firmware")) return 0;
#endif
    if (argc < 2)
        return 2;
    scanning = !strcmp(argv[1], "scan");
    FE *fe = setup();
    int result = 0;
    if (scanning) {
        for (int i = 0; i < 36 && !stopped; i++) {
            int f = i < 28 ? 474000 + i * 8000 : 177500 + (i - 28) * 7000;
            fprintf(stderr, "SCAN %d %d\n", i + 1, f);
            if (lock(fe, f) && !stopped) {
                scan_init();
                capture(7.5);
                scan_print(f);
            }
        }
    } else {
        int f = atoi(argv[1]);
        if (f < 174000 || f > 694000)
            fail("Invalid frequency.");
        if (lock(fe, f) || (!stopped && lock(fe, f))) {
            capture(argc > 2 ? atoi(argv[2]) : 1e10);
        } else if (!stopped) {
            fprintf(stderr, "ERROR No signal. Check your antenna and try again.\n");
            result = 3; // No signal. Both clients may retry another frequency.
        }
    }
    fe->ops.sleep(fe);
    fe->ops.release(fe);
    wr(0x12, 0x27);
    libusb_set_interface_alt_setting(usb, 0, 0);
    return result;
}
