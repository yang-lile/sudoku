/* 序列号：题族字母 + 生成版本 + 8 位 base32（35 位编号 + 5 位校验），形如 C1-0000-03V7。 */
#include "internal.h"

/* 题族的字母，下标即题族编号（8 是随机摆放）。只增不改：已发出的序列号要一直有效 */
static const char kFamilyLetter[SDK_FAMILY_COUNT + 1] = "CDWMAPJKRNGFEBXQTVHZSY";
/* Crockford base32：不含容易混淆的 I L O U */
static const char kB32[33] = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";

/* 5 位校验：单个字符输错或相邻两个字符写反时基本都能发现 */
static unsigned serial_check(int family, uint64_t number) {
  uint64_t z = (number + 1) * 0x9E3779B97F4A7C15ULL + (uint64_t)family * 0xD1B54A32D192ED03ULL;
  z ^= z >> 32;
  z *= 0xBF58476D1CE4E5B9ULL;
  return (unsigned)(z >> 59);
}

int valid_serial(int32_t family, uint64_t number) {
  return family >= 0 && family < SDK_FAMILY_COUNT && !(number >> SDK_NUMBER_BITS);
}

int32_t sdk_serial_encode(int32_t family, uint64_t number, char *out) {
  uint64_t v;
  int i, p = 0;
  if (!valid_serial(family, number)) return 0;
  v = (number << 5) | serial_check(family, number);
  out[p++] = kFamilyLetter[family];
  out[p++] = (char)('0' + SDK_GEN_VERSION);
  for (i = 0; i < 8; i++) {
    if (i % 4 == 0) out[p++] = '-';
    out[p++] = kB32[(v >> (35 - 5 * i)) & 31];
  }
  out[p] = 0;
  return 1;
}

int32_t sdk_serial_decode(const char *text, int32_t *family, uint64_t *number) {
  char s[10];
  int n = 0, i, k, fam = -1;
  uint64_t v = 0;
  for (; *text; text++) {
    char ch = *text;
    if (ch == '-' || ch == ' ') continue;
    if (n == 10) return 0;
    if (ch >= 'a' && ch <= 'z') ch = (char)(ch - 32);
    s[n++] = ch;
  }
  if (n != 10) return 0;
  for (i = 0; i < SDK_FAMILY_COUNT; i++)
    if (kFamilyLetter[i] == s[0]) fam = i;
  if (fam < 0 || s[1] < '0' || s[1] > '9') return 0;
  for (i = 2; i < 10; i++) {
    char ch = s[i] == 'O' ? '0' : s[i] == 'I' || s[i] == 'L' ? '1' : s[i];
    for (k = 0; k < 32 && kB32[k] != ch; k++) {
    }
    if (k == 32) return 0;
    v = v << 5 | (uint64_t)k;
  }
  if (s[1] != '0' + SDK_GEN_VERSION) return -1;
  if (serial_check(fam, v >> 5) != (v & 31)) return 0;
  *family = fam;
  *number = v >> 5;
  return 1;
}
