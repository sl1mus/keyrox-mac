#include "../keyrox_parse.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    int n = 99;
    assert(keyrox_parse_uint("0", 0, 4, &n) == 0 && n == 0);
    assert(keyrox_parse_uint("4", 0, 4, &n) == 0 && n == 4);
    const char *bad[] = {"", "x", "2x", "-1", "+1", " 1", "1 ", "5", "999999999999999999999"};
    for (unsigned i = 0; i < sizeof(bad)/sizeof(bad[0]); ++i)
        assert(keyrox_parse_uint(bad[i], 0, 4, &n) != 0 && n == 4);
    uint8_t r = 0, g = 0, b = 0;
    assert(keyrox_parse_color("#00ff88", &r, &g, &b) == 0 && r == 0 && g == 255 && b == 136);
    assert(keyrox_parse_color("255,0,17", &r, &g, &b) == 0 && r == 255 && g == 0 && b == 17);
    const char *bad_color[] = {"#123", "#12zz34", "0,0,256", "0,0,0x", "1,,2", "1,2,", "1,2,3,4", "-1,2,3", "999999999999999999999,0,0"};
    for (unsigned i = 0; i < sizeof(bad_color)/sizeof(bad_color[0]); ++i)
        assert(keyrox_parse_color(bad_color[i], &r, &g, &b) != 0 && r == 255 && g == 0 && b == 17);
    puts("PASS: strict CLI integer and RGB parsing");
    return 0;
}
