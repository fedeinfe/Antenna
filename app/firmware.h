// SPDX-License-Identifier: GPL-2.0-only
#pragma once
#include <CommonCrypto/CommonDigest.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static bool matches_hash(const void *bytes, size_t size, const char *sha256) {
    if (size > UINT_MAX) return false;
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    char hex[2 * sizeof hash + 1];
    CC_SHA256(bytes, (CC_LONG)size, hash);
    for (size_t i = 0; i < sizeof hash; i++) sprintf(hex + i * 2, "%02x", hash[i]);
    return !strcmp(hex, sha256);
}

static unsigned char fw_drxd_a2_1_1_fw[11564], fw_drxd_b1_1_1_fw[11564], fw_xc3028_v27_fw[66220];
static const struct image {
    const char *name;
    unsigned char *data;
    size_t size;
    const char *sha;
} images[] = {
    {"drxd-a2-1.1.fw", fw_drxd_a2_1_1_fw, sizeof fw_drxd_a2_1_1_fw,
     "fcf3665c18bbddaf9f0cc9250d14e7ab3ba5f5ffbf6d8f5d94d325645fac4f09"},
    {"drxd-b1-1.1.fw", fw_drxd_b1_1_1_fw, sizeof fw_drxd_b1_1_1_fw,
     "ff314e564fa60fe7bdd97f91546888f23b059782b460cdde2ade22779cd34174"},
    {"xc3028-v27.fw", fw_xc3028_v27_fw, sizeof fw_xc3028_v27_fw,
     "0d4cfd7974a19a94f4d42eb2d160d5a3e71cca1cfa61bd2cc063cf3f36ffd32e"}
};
#define IMAGE_COUNT (sizeof images / sizeof images[0])

static bool read_image(const char *dir, const struct image *img) {
    char path[PATH_MAX];
    if (!dir || snprintf(path, sizeof path, "%s/%s", dir, img->name) >= (int)sizeof path)
        return false;
    FILE *f = fopen(path, "rb");
    if (!f) return false;
    bool ok = fread(img->data, 1, img->size, f) == img->size && fgetc(f) == EOF && !ferror(f);
    fclose(f);
    return ok && matches_hash(img->data, img->size, img->sha);
}
static bool load_images(const char *dir) {
    for (size_t i = 0; i < IMAGE_COUNT; i++)
        if (!read_image(dir, &images[i])) return false;
    return true;
}
