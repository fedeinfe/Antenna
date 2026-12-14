// SPDX-License-Identifier: GPL-2.0-only
#include "scan.h"
int main(int argc, char **argv) {
    if (argc != 2) return 2;
    FILE *f = fopen(argv[1], "rb");
    if (!f) return 1;
    unsigned char packet[188];
    scan_init();
    while (fread(packet, 1, sizeof packet, f) == sizeof packet) scan_packet(packet);
    fclose(f);
    scan_print(546000);
    return 0;
}
