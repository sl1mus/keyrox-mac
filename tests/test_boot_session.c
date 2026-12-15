#include "../keyrox_boot_session.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

int main(void) {
    char first[KR_BOOT_ID_LENGTH+1] = {0}, second[KR_BOOT_ID_LENGTH+1] = {0};
    assert(keyrox_valid_boot_id("12345678-1234-1234-1234-123456789abc"));
    assert(!keyrox_valid_boot_id("00000000-0000-0000-0000-000000000000"));
    assert(!keyrox_valid_boot_id("12345678-1234-1234-1234-123456789abz"));
    assert(!keyrox_valid_boot_id("12345678_1234-1234-1234-123456789abc"));
    assert(!keyrox_valid_boot_id(NULL));
    assert(!keyrox_valid_boot_id(""));
    assert(!keyrox_valid_boot_id("short"));
    assert(keyrox_read_boot_id(first));
    assert(keyrox_read_boot_id(second));
    assert(strcmp(first,second)==0);
    puts("PASS: real macOS boot-session UUID available, stable and valid (value omitted)");
    return 0;
}
