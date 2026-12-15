/* Real portable production functions; no device access.
 * All supplied buffers satisfy the pointer/length contract. */
#include "../keyrox_proto.h"
#include "../keyrox_keys.h"
#include "../keyrox_parse.h"
#include <assert.h>
#include <errno.h>
#include <stdlib.h>
#include <strings.h>
#include <limits.h>

static int decimal_oracle(const char *s, unsigned max) {
    if (!*s || strspn(s, "0123456789") != strlen(s)) return -1;
    errno = 0;
    unsigned long n = strtoul(s, NULL, 10);
    return errno || n > max ? -1 : (int)n;
}
static int mode_oracle(const char *s) {
    static const char *names[] = {"const","wave","cross","point","custom","stars","snow","rain",
        "spectrum","breathe","line_diff","plumflower","heartrate","shoot","rotate","rect_cone",
        "circle_diff","off","multilayer","multizone"};
    static const char *aliases[] = {"static","rainbow","cycle","close","radar","ripple"};
    static const int modes[] = {0,1,8,17,15,16};
    for (unsigned i=0;i<sizeof(names)/sizeof(*names);i++) if (!strcasecmp(s,names[i])) return (int)i;
    for (unsigned i=0;i<sizeof(aliases)/sizeof(*aliases);i++) if (!strcasecmp(s,aliases[i])) return modes[i];
    return decimal_oracle(s,19);
}
static int color_oracle(const char *s, uint8_t rgb[3]) {
    if (*s == '#' || !strchr(s, ',')) {
        if (*s == '#') ++s;
        if (strlen(s)!=6 || strspn(s,"0123456789abcdefABCDEF")!=6) return -1;
        unsigned long n=strtoul(s,NULL,16);
        rgb[0]=(uint8_t)(n>>16); rgb[1]=(uint8_t)(n>>8); rgb[2]=(uint8_t)n;
        return 0;
    }
    char copy[1025]; size_t n=strlen(s);
    assert(n<sizeof(copy)); memcpy(copy,s,n+1);
    char *p=copy;
    for (int i=0;i<3;i++) {
        char *comma=strchr(p,',');
        if ((i<2 && !comma)||(i==2 && comma)) return -1;
        if (comma) *comma=0;
        int v=decimal_oracle(p,255);
        if (v<0) return -1;
        rgb[i]=(uint8_t)v;
        if (comma) p=comma+1;
    }
    return 0;
}
static void check_strings(const uint8_t *data,size_t size) {
    char text[1025];
    assert(size<sizeof(text));
    memcpy(text,data,size); text[size]=0;
    int actual=-999, expected=decimal_oracle(text,4);
    int rc=keyrox_parse_uint(text,0,4,&actual);
    assert((rc==0)==(expected>=0));
    assert(actual==(expected>=0?expected:-999));
    actual=-999; expected=decimal_oracle(text,INT_MAX);
    rc=keyrox_parse_uint(text,0,INT_MAX,&actual);
    assert((rc==0)==(expected>=0));
    assert(actual==(expected>=0?expected:-999));
    actual=-999;
    expected=decimal_oracle(text,4);
    rc=keyrox_parse_uint(text,2,4,&actual);
    assert((rc==0)==(expected>=2));
    assert(actual==(expected>=2?expected:-999));
    assert(keyrox_parse_uint(NULL,0,4,&actual)!=0);
    assert(keyrox_parse_uint(text,0,4,NULL)!=0);
    assert(keyrox_parse_uint(text,-1,4,&actual)!=0);
    assert(keyrox_parse_uint(text,4,3,&actual)!=0);
    assert(keyrox_string_to_mode(NULL)==-1);
    assert(keyrox_string_to_mode(text)==mode_oracle(text));
    uint8_t want[3]={0}, got[3]={91,92,93};
    int want_rc=color_oracle(text,want);
    rc=keyrox_parse_color(text,&got[0],&got[1],&got[2]);
    assert((rc==0)==(want_rc==0));
    if (rc==0) assert(memcmp(want,got,3)==0);
    else assert(got[0]==91 && got[1]==92 && got[2]==93);
    assert(keyrox_parse_color(NULL,&got[0],&got[1],&got[2])!=0);
    assert(keyrox_parse_color(text,NULL,&got[1],&got[2])!=0);
    assert(keyrox_parse_color(text,&got[0],NULL,&got[2])!=0);
    assert(keyrox_parse_color(text,&got[0],&got[1],NULL)!=0);
}
static void check_packets(const uint8_t *data,size_t size) {
    uint8_t bytes[KEYROX_PAYLOAD_MAX];
    for(size_t i=0;i<sizeof(bytes);i++) bytes[i]=data[i%size];
    unsigned len=((unsigned)bytes[0]<<8)|bytes[1];
    uint32_t offset=((uint32_t)bytes[2]<<24)|((uint32_t)bytes[3]<<16)|((uint32_t)bytes[4]<<8)|bytes[5];
    keyrox_packet_t packet;
    bool use_data=(bytes[6]&1)!=0;
    keyrox_packet_init(&packet,bytes[7],bytes[8],offset,use_data?bytes:NULL,(uint16_t)len);
    unsigned clamped=len>KEYROX_PAYLOAD_MAX?KEYROX_PAYLOAD_MAX:len;
    assert(packet.len==clamped && packet.offset==offset && packet.cmd==bytes[7] && packet.subcmd==bytes[8]);
    for(size_t i=0;i<KEYROX_PAYLOAD_MAX;i++) assert(packet.data[i]==(use_data&&i<clamped?bytes[i]:0));
    keyrox_packet_init(NULL,0,0,0,NULL,0);
    keyrox_color_t colors[KEYROX_TKL_KEY_COUNT];
    for(size_t i=0;i<KEYROX_TKL_KEY_COUNT;i++) colors[i]=(keyrox_color_t){bytes[4*i],bytes[4*i+1],bytes[4*i+2],bytes[4*i+3]};
    size_t count=bytes[9]; bool use_colors=(bytes[10]&1)!=0;
    keyrox_matrix_packet_init(&packet,use_colors?colors:NULL,count);
    assert(packet.cmd==KEYROX_CMD_REMAP && packet.len==KEYROX_MATRIX_FRAME_LENGTH && packet.offset==0 && packet.subcmd==0);
    uint8_t expected[KEYROX_PAYLOAD_MAX]={0};
    for(size_t i=0;use_colors&&i<count&&i<KEYROX_TKL_KEY_COUNT;i++) {
        size_t pos=(size_t)KEYROX_LED_POSITIONS[i]*4;
        assert(pos+4<=KEYROX_MATRIX_FRAME_LENGTH);
        memcpy(expected+pos,&colors[i],4);
    }
    assert(memcmp(expected,packet.data,sizeof(expected))==0);
    keyrox_matrix_packet_init(NULL,NULL,0);
    for(unsigned w=0;w<256;w++) {
        int m=keyrox_mode_from_wire((uint8_t)w);
        if(w<=12) assert(m>=0 && m<KEYROX_MODE_COUNT && keyrox_mode_to_wire((keyrox_mode_t)m)==(int)w);
        else assert(m==-1);
    }
    int mode=(int)bytes[11]-128;
    assert(keyrox_mode_to_string((keyrox_mode_t)mode)!=NULL);
    int wire=keyrox_mode_to_wire((keyrox_mode_t)mode);
    assert(wire==-1 || keyrox_mode_from_wire((uint8_t)wire)==mode);
}
int LLVMFuzzerTestOneInput(const uint8_t *data,size_t size) {
    if(!size || size>1024) return 0;
    if(data[0]&1) { if(size>1) check_packets(data+1,size-1); }
    else check_strings(data+1,size-1);
    return 0;
}
