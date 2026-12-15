#include "../keyrox_recovery.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static int held, busy, health, reset_rc, reenum_rc, first_wait, second_wait, waits;
static char trace[16];
static unsigned used;
static void event(char c) { assert(used < sizeof(trace)-1); trace[used++] = c; trace[used] = 0; }
static int acquire(void) { assert(!held); event('L'); if (busy) return -1; held=1; return 7; }
static void release(int token) { assert(held && token==7); event('U'); held=0; }
static int probe(void) { assert(held); event('P'); return health; }
static int reset(void) { assert(held); event('R'); return reset_rc; }
static int wait_hid(void) { assert(held); event('W'); return waits++ == 0 ? first_wait : second_wait; }
static int reenum(void) { assert(held); event('E'); return reenum_rc; }
static const keyrox_recovery_ops ops = {acquire, release, probe, reset, wait_hid, reenum};
static void init(void) { assert(!held); used=0; trace[0]=0; busy=reset_rc=reenum_rc=first_wait=second_wait=waits=0; health=-1; }
static void run(bool automatic, int expected, const char *order) {
    assert(keyrox_run_recovery(&ops, automatic)==expected);
    assert(!held && strcmp(trace,order)==0);
}
int main(void) {
    init(); busy=1; run(true,-5,"L");
    init(); busy=1; run(false,-5,"L");
    init(); health=0; run(true,0,"LPU");
    init(); health=0; run(false,0,"LRWU");
    init(); reset_rc=-1; run(true,-1,"LPRU");
    init(); run(true,0,"LPRWU");
    init(); first_wait=-4; run(true,0,"LPRWEWU");
    init(); reset_rc=-3; reenum_rc=-2; run(true,-2,"LPREU");
    init(); first_wait=second_wait=-4; run(true,-4,"LPRWEWU");
    puts("PASS: recovery arbitration, healthy skip, busy, manual, absent and fallback; lock released");
    return 0;
}
