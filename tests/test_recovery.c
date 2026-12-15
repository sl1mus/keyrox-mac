#include "../keyrox_recovery.h"
#include "../keyrox_target_policy.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static int held, busy, health, prepare_rc, reset_rc, reenum_rc, first_wait, second_wait, waits;
static char trace[24];
static unsigned used;
static int ctx;
static void event(char c) { assert(used < sizeof(trace)-1); trace[used++] = c; trace[used] = 0; }
static void check(void *p) { assert(held && p == &ctx); }
static int acquire(void) { assert(!held); event('L'); if (busy) return -1; held=1; return 7; }
static void release(int token) { assert(held && token==7); event('U'); held=0; }
static int prepare(void *p) { check(p); event('T'); return prepare_rc; }
static int probe(void *p) { check(p); event('P'); return health; }
static int reset(void *p) { check(p); event('R'); return reset_rc; }
static int wait_hid(void *p) { check(p); event('W'); return waits++ == 0 ? first_wait : second_wait; }
static int reenum(void *p) { check(p); event('E'); return reenum_rc; }
static const keyrox_recovery_ops ops = {acquire, release, prepare, probe, reset, wait_hid, reenum};
static void init(void) { assert(!held); used=0; trace[0]=0; busy=prepare_rc=reset_rc=reenum_rc=first_wait=second_wait=waits=0; health=-1; }
static void run(bool automatic, int expected, const char *order) {
    assert(keyrox_run_recovery(&ops, automatic, &ctx)==expected);
    assert(!held && strcmp(trace,order)==0);
}
int main(void) {
    init(); busy=1; run(true,-5,"L");
    init(); busy=1; run(false,-5,"L");
    init(); health=0; run(true,0,"LTPU");
    init(); health=0; run(false,0,"LTRWU");
    init(); reset_rc=-1; run(true,-1,"LTPRU");
    init(); run(true,0,"LTPRWU");
    init(); first_wait=-4; run(true,0,"LTPRWEWU");
    init(); reset_rc=-3; reenum_rc=-2; run(true,-2,"LTPREU");
    init(); first_wait=second_wait=-4; run(true,-4,"LTPRWEWU");
    init(); prepare_rc=-6; run(true,-6,"LTU");
    init(); prepare_rc=-6; run(false,-6,"LTU");
    init(); prepare_rc=-1; run(true,-1,"LTU");
    init(); health=-6; run(true,-6,"LTPU");
    init(); reset_rc=-6; run(true,-6,"LTPRU");
    init(); first_wait=-6; run(true,-6,"LTPRWU");
    init(); first_wait=-4; reenum_rc=-6; run(true,-6,"LTPRWEU");
    init(); first_wait=-4; second_wait=-6; run(true,-6,"LTPRWEWU");
    assert(keyrox_target_count(0,true)==KR_TARGET_ABSENT);
    assert(keyrox_target_count(1,true)==KR_TARGET_OK);
    assert(keyrox_target_count(2,true)==KR_TARGET_AMBIGUOUS);
    assert(keyrox_target_count(99,true)==KR_TARGET_AMBIGUOUS);
    assert(keyrox_target_count(1,false)==KR_TARGET_UNKNOWN);
    assert(keyrox_target_matches(KR_TARGET_OK,10,10));
    assert(!keyrox_target_matches(KR_TARGET_OK,10,11));
    assert(!keyrox_target_matches(KR_TARGET_OK,0,0));
    assert(!keyrox_target_matches(KR_TARGET_AMBIGUOUS,10,10));
    assert(!keyrox_target_matches(KR_TARGET_UNKNOWN,10,10));
    puts("PASS: 17 recovery traces and 10 target checks; no fallback to changed or ambiguous device");
    return 0;
}
