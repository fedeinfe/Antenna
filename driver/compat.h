// SPDX-License-Identifier: GPL-2.0-only
#pragma once
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
typedef uint8_t u8;
typedef int8_t s8;
typedef uint16_t u16;
typedef int16_t s16;
typedef uint32_t u32;
typedef int32_t s32;
typedef uint64_t u64;
typedef int64_t s64;
#define printk(...) fprintf(stderr, __VA_ARGS__)
#define KERN_ERR ""
#define KERN_INFO ""
#define fallthrough __attribute__((fallthrough))
#define do_div(a, b) ((a) /= (b))
#define IS_REACHABLE(x) 1
#define msleep(t) usleep((t) * 1000)
#define kzalloc(n, f) calloc(1, n)
#define kfree free
static inline void *kmemdup(const void *src, size_t n, int flags) {
    void *out = malloc(n);
    return out ? memcpy(out, src, n) : NULL;
}
#define GFP_KERNEL 0
// All demodulator calls are serialized on a single thread.
struct mutex {
    int unused;
};
#define mutex_lock(x) ((void)0)
#define mutex_unlock(x) ((void)0)
#define mutex_init(x) ((void)0)
struct firmware {
    u8 *data;
    size_t size;
};
struct device;
struct i2c_adapter;
struct i2c_msg {
    int addr, flags, len;
    u8 *buf;
};
#define I2C_M_RD 1
int i2c_transfer(struct i2c_adapter *, struct i2c_msg *, int);
int request_firmware(const struct firmware **, const char *, struct device *);
void release_firmware(const struct firmware *);
enum fe_status {
    FE_HAS_SIGNAL = 1,
    FE_HAS_CARRIER = 2,
    FE_HAS_VITERBI = 4,
    FE_HAS_SYNC = 8,
    FE_HAS_LOCK = 16
};
enum {
    HIERARCHY_AUTO = 0,
    HIERARCHY_1,
    HIERARCHY_2,
    HIERARCHY_4,
    TRANSMISSION_MODE_2K,
    TRANSMISSION_MODE_8K,
    GUARD_INTERVAL_1_32,
    GUARD_INTERVAL_1_16,
    GUARD_INTERVAL_1_8,
    GUARD_INTERVAL_1_4,
    QPSK,
    QAM_16,
    QAM_64,
    FEC_1_2,
    FEC_2_3,
    FEC_3_4,
    FEC_5_6,
    FEC_7_8,
    INVERSION_ON
};
struct dtv_frontend_properties {
    u32 frequency, bandwidth_hz, inversion, transmission_mode, guard_interval, hierarchy, modulation,
        code_rate_HP;
};
struct dvb_frontend_tune_settings {
    int min_delay_ms, max_drift, step_size;
};
struct dvb_frontend;
typedef struct dvb_frontend FE;
struct dvb_frontend_ops {
    struct {
        int (*set_params)(FE *);
    } tuner_ops;
    int (*init)(FE *), (*sleep)(FE *), (*set_frontend)(FE *), (*i2c_gate_ctrl)(FE *, int);
    void (*release)(FE *);
    int (*get_tune_settings)(FE *, struct dvb_frontend_tune_settings *);
    int (*read_status)(FE *, enum fe_status *);
    int (*read_signal_strength)(FE *, u16 *), (*read_snr)(FE *, u16 *);
    int (*read_ber)(FE *, u32 *), (*read_ucblocks)(FE *, u32 *);
};
struct dvb_frontend {
    struct dvb_frontend_ops ops;
    void *demodulator_priv;
    struct dtv_frontend_properties dtv_property_cache;
};
