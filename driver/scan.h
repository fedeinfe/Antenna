// SPDX-License-Identifier: GPL-2.0-only
// PSI/SI reader. Called only with complete 188-byte transport packets.
#pragma once
#include "compat.h"
void scan_init(void);
void scan_packet(const u8 *p);
void scan_print(int khz);
bool scan_ready(void);
