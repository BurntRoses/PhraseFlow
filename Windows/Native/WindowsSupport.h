#pragma once
#include <stdint.h>
#include "VoiceBridge.h"
int pf_readable(const char *path);
int pf_word_ranges(const uint16_t *text,int len,int32_t *pairs);
int pf_digest(const uint8_t *data,int len,uint8_t *digest);
int pf_gb18030(const uint8_t *bytes,int n,uint16_t *dest,int capacity);
