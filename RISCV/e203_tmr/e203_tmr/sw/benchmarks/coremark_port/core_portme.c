// E203 RTL functional port. One iteration is NOT a publishable CoreMark score.
#include "coremark.h"
#include <stdarg.h>
__attribute__((section(".bench_config"))) volatile ee_u32 config[4]={0};
__attribute__((section(".signature"))) volatile ee_u32 output[4]={0};
volatile ee_s32 seed1_volatile=0,seed2_volatile=0,seed3_volatile=0x66;
volatile ee_s32 seed4_volatile=1,seed5_volatile=0;
ee_u32 default_num_contexts=1;
static ee_u32 first,last;
extern void bench_begin(void),bench_end(void);
static ee_u32 ticks(void){ee_u32 x;__asm__ volatile("csrr %0,mcycle":"=r"(x));return x;}
void start_time(void){bench_begin();first=ticks();}
void stop_time(void){last=ticks();bench_end();}
CORE_TICKS get_time(void){return last-first;}
secs_ret time_in_secs(CORE_TICKS t){return t/250000000u;}
void portable_init(core_portable *p,int *argc,char *argv[]){
 (void)argc;(void)argv;p->portable_id=1;
 if(config[0])*(volatile ee_u32 *)0x10012000=1;
}
void portable_fini(core_portable *p){p->portable_id=0;}
static int contains(const char *s,const char *q){for(;*s;s++){const char *a=s,*b=q;while(*a&&*a==*b){a++;b++;}if(!*b)return 1;}return 0;}
int ee_printf(const char *fmt,...){
 va_list ap;va_start(ap,fmt);
 int idx=contains(fmt,"crclist")?0:contains(fmt,"crcmatrix")?1:contains(fmt,"crcstate")?2:-1;
 if(idx>=0){(void)va_arg(ap,int);output[idx]=(ee_u32)va_arg(ap,int);}
 if(contains(fmt,"seedcrc"))output[3]=(ee_u32)va_arg(ap,int);
 va_end(ap);return 0;
}
void *memcpy(void *d,const void *s,ee_size_t n){ee_u8 *a=d;const ee_u8 *b=s;while(n--)*a++=*b++;return d;}
