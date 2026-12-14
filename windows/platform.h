// SPDX-License-Identifier: GPL-2.0-only
// Windows-only support for the receiver process. No firmware is linked into the executable.
#pragma once
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <bcrypt.h>
#include <fcntl.h>
#include <io.h>
#include <wchar.h>
#undef interface

static u8 fw_drxd_a2_1_1_fw[11564], fw_drxd_b1_1_1_fw[11564], fw_xc3028_v27_fw[66220];

static bool read_image(const wchar_t *file, u8 *bytes, size_t size, const char *sha256) {
    wchar_t path[32768];
    const wchar_t *dir = _wgetenv(L"ANTENNA_FW");
    if (!dir || swprintf(path, 32768, L"%ls\\%ls", dir, file) < 0)
        return false;
    FILE *f = _wfopen(path, L"rb");
    if (!f) return false;
    bool valid = fread(bytes, 1, size, f) == size && fgetc(f) == EOF && !ferror(f);
    fclose(f);
    if (!valid) return false;

    BCRYPT_ALG_HANDLE alg = NULL;
    UCHAR hash[32];
    if (BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, NULL, 0) != 0) return false;
    NTSTATUS rc = BCryptHash(alg, NULL, 0, bytes, (ULONG)size, hash, sizeof hash);
    BCryptCloseAlgorithmProvider(alg, 0);
    if (rc != 0) return false;
    char hex[65];
    for (int i = 0; i < 32; ++i) sprintf(hex + i * 2, "%02x", hash[i]);
    return strcmp(hex, sha256) == 0;
}
static bool load_images(void) {
    return read_image(L"drxd-a2-1.1.fw", fw_drxd_a2_1_1_fw, sizeof fw_drxd_a2_1_1_fw,
                      "fcf3665c18bbddaf9f0cc9250d14e7ab3ba5f5ffbf6d8f5d94d325645fac4f09") &&
           read_image(L"drxd-b1-1.1.fw", fw_drxd_b1_1_1_fw, sizeof fw_drxd_b1_1_1_fw,
                      "ff314e564fa60fe7bdd97f91546888f23b059782b460cdde2ade22779cd34174") &&
           read_image(L"xc3028-v27.fw", fw_xc3028_v27_fw, sizeof fw_xc3028_v27_fw,
                      "0d4cfd7974a19a94f4d42eb2d160d5a3e71cca1cfa61bd2cc063cf3f36ffd32e");
}
// Closing the parent's stdin pipe also stops an orphaned tuner.
static bool stop_requested(void) {
    HANDLE h = GetStdHandle(STD_INPUT_HANDLE);
    if (GetFileType(h) != FILE_TYPE_PIPE) return false;
    DWORD available = 0;
    return !PeekNamedPipe(h, NULL, 0, NULL, &available, NULL) || available > 0;
}
static double now(void) { return GetTickCount64() / 1000.0; }
