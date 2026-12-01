// HMR/TMR G5: deterministic kernels, independent host references.
#include <stdint.h>
#define MMIO(a) (*(volatile uint32_t *)(a))
__attribute__((section(".bench_config"))) volatile uint32_t config[5] = {0,0,0,0,0};
__attribute__((section(".signature"))) volatile uint32_t output[128] = {0};
volatile uint32_t *const input = (volatile uint32_t *)0x90000100;
volatile uint32_t *const work = (volatile uint32_t *)0x90000800;
extern void bench_begin(void), bench_end(void), frame_begin(void), frame_end(void);
static uint32_t crc(unsigned n) {
 uint32_t c=~0u;
 for(unsigned i=0;i<n;i++){c^=input[i]&255u;for(unsigned b=0;b<8;b++)c=(c>>1)^((0u-(c&1u))&0xedb88320u);}
 return ~c;
}
static void kernel(void) {
#if KIND == 0 || KIND == 5
 for(unsigned j=0;j<4;j++) output[j]=crc(KIND==5?32:128);
#elif KIND == 1
 for(unsigned j=0;j<64;j++){uint32_t s=0;for(unsigned k=0;k<8;k++)s+=input[j+k]*(k+1);output[j]=s;}
#elif KIND == 2
 for(unsigned i=0;i<8;i++)for(unsigned j=0;j<8;j++){uint32_t s=0;for(unsigned k=0;k<8;k++)s+=input[i*8+k]*input[64+k*8+j];output[i*8+j]=s;}
#elif KIND == 3
 for(unsigned i=0;i<64;i++)work[i]=input[i];
 for(unsigned i=1;i<64;i++){uint32_t v=work[i];unsigned j=i;while(j&&work[j-1]>v){work[j]=work[j-1];j--;}work[j]=v;}
 for(unsigned i=0;i<64;i++)output[i]=work[i];
#elif KIND == 4
 for(unsigned r=0;r<8;r++)for(unsigned i=0;i<128;i++)work[i]=input[i];
 for(unsigned i=0;i<128;i++)output[i]=work[i];
#endif
}
int main(void) {
 for(unsigned i=0;i<128;i++)input[i]=(i*37u+11u)&255u;
 if(config[0]) {
  MMIO(0x10012000)=config[0]==1?1:7;
  MMIO(0x0c00003c)=1; MMIO(0x0c002000)=1u<<15; MMIO(0x0c200000)=0;
  if(config[0]==2){__asm__ volatile("csrs mie,%0"::"r"(1u<<11));__asm__ volatile("csrsi mstatus,8");}
  if(config[1])MMIO(0x1001201c)=(64u<<16)|2;
 }
 bench_begin();
#if KIND == 5
 // Host-provided free-running platform timer (CPU cycles), unaffected by restore.
 volatile uint32_t *timer=(volatile uint32_t *)0x90000020;
 uint32_t next=*timer; config[4]=next;
 for(unsigned j=0;j<5;j++){
  while((int32_t)(*timer-next)<0){}
  frame_begin(); kernel(); frame_end(); next+=config[2];
 }
#else
 kernel();
#endif
 if(config[3])while(MMIO(0x10012010)==0){}
 bench_end();
 __asm__ volatile("csrci mstatus,8");
 return 0;
}
