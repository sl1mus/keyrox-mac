#ifndef KEYROX_PARSE_H
#define KEYROX_PARSE_H
#include <stdint.h>
#include <string.h>

/* Parse decimal digits with an explicit bound; no sign, suffix or overflow. */
static inline int keyrox_parse_digits(const char **cursor, int max, int *out) {
    const char *p = *cursor;
    if (*p < '0' || *p > '9') return -1;
    int value = 0;
    do {
        int digit = *p - '0';
        if (value > max / 10 || (value == max / 10 && digit > max % 10)) return -1;
        value = value * 10 + digit;
        ++p;
    } while (*p >= '0' && *p <= '9');
    *cursor = p;
    *out = value;
    return 0;
}
static inline int keyrox_parse_uint(const char *text, int min, int max, int *out) {
    int value;
    if (!text || !out || min < 0 || max < min ||
        keyrox_parse_digits(&text, max, &value) || *text || value < min) return -1;
    *out = value;
    return 0;
}
static inline int keyrox_hex_digit(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}
static inline int keyrox_parse_color(const char *text, uint8_t *r, uint8_t *g, uint8_t *b) {
    if (!text || !r || !g || !b) return -1;
    int values[3];
    if (*text == '#' || !strchr(text, ',')) {
        if (*text == '#') ++text;
        if (strlen(text) != 6) return -1;
        for (int i = 0; i < 3; ++i) {
            int hi = keyrox_hex_digit(text[i * 2]), lo = keyrox_hex_digit(text[i * 2 + 1]);
            if (hi < 0 || lo < 0) return -1;
            values[i] = hi * 16 + lo;
        }
    } else {
        for (int i = 0; i < 3; ++i) {
            if (keyrox_parse_digits(&text, 255, &values[i])) return -1;
            if (i < 2 && *text++ != ',') return -1;
        }
        if (*text) return -1;
    }
    *r = (uint8_t)values[0]; *g = (uint8_t)values[1]; *b = (uint8_t)values[2];
    return 0;
}
#endif
