#define _POSIX_C_SOURCE 200809L
/* F-8: trusted Linux management client. UIO pages must be mapped as device memory. */
#include <errno.h>
#include <fcntl.h>
#include <getopt.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include "tmro_ipc_protocol.h"
struct device { int fd;volatile uint32_t *reg; };
static double now(void) { struct timespec t;clock_gettime(CLOCK_MONOTONIC,&t);return t.tv_sec+t.tv_nsec*1e-9; }
static void nap(void) { struct timespec t={0,1000000};nanosleep(&t,0); }
static void die(const char *message) { fprintf(stderr,"IPC_ERROR %s\n",message);exit(1); }
static uint32_t read_reg(struct device *d,unsigned off) { uint32_t v=d->reg[off/4];tmro_ipc_fence();return v; }
static void write_reg(struct device *d,unsigned off,uint32_t v) { tmro_ipc_fence();d->reg[off/4]=v;tmro_ipc_fence(); }
static struct device open_device(const char *path) {
 struct device d;d.fd=open(path,O_RDWR|O_SYNC);if(d.fd<0)die("open UIO failed");
 if(flock(d.fd,LOCK_EX|LOCK_NB))die("UIO already owned by another cooperating process");
 d.reg=mmap(NULL,4096,PROT_READ|PROT_WRITE,MAP_SHARED,d.fd,0);
 if(d.reg==MAP_FAILED)die("mmap UIO failed");
 return d;
}
static void wait_mask(struct device *d,unsigned off,uint32_t mask,uint32_t expected,double seconds) {
 double end=now()+seconds;
 while((read_reg(d,off)&mask)!=expected) { if(now()>end)die("timeout waiting for hardware");nap(); }
}
static void memory(struct device *d,uint32_t addr,uint32_t value,int read,double seconds) {
 write_reg(d,0xb0,addr);write_reg(d,0xb4,value);write_reg(d,0xb8,read?1:0);
 wait_mask(d,0xbc,1,0,seconds);if(read_reg(d,0xbc)&4)die("TCM transfer failed; reset fabric before retrying");
}
static void load_firmware(const char *uio,const char *file,double seconds) {
 struct device d=open_device(uio);
 if(read_reg(&d,0)!=0x54464931u || read_reg(&d,4)!=IPC_ABI || (read_reg(&d,0xcc)&15)!=15)die("wrong laboratory ID/ABI/capabilities");
 FILE *f=fopen(file,"rb");if(!f)die("firmware open failed");
 unsigned char image[65540];size_t n=fread(image,1,sizeof(image),f);int failed=ferror(f);fclose(f);
 if(failed || !n || n>65536)die("firmware must contain 1..65536 raw RV32 bytes");
 while(n&3)image[n++]=0;
 write_reg(&d,0xc4,1);wait_mask(&d,0xc4,3,3,seconds);
 for(size_t i=0;i<n;i+=4) {
  uint32_t word=(uint32_t)image[i]|(uint32_t)image[i+1]<<8|(uint32_t)image[i+2]<<16|(uint32_t)image[i+3]<<24;
  memory(&d,(uint32_t)i,word,0,seconds);memory(&d,(uint32_t)i,0,1,seconds);
  if(read_reg(&d,0xc0)!=word)die("majority ITCM readback mismatch");
 }
 uint32_t old=read_reg(&d,0x54);if(old==UINT32_MAX)die("boot counter exhausted");
 memory(&d,0x10000,old,0,seconds);
 write_reg(&d,0xc8,0x80000000);write_reg(&d,0xc4,2);
 wait_mask(&d,0x54,UINT32_MAX,old+1,seconds);wait_mask(&d,0x50,UINT32_MAX,0x1234,seconds);
 munmap((void *)d.reg,4096);close(d.fd);
}
static uint32_t number(const char *s) {
 char *end;errno=0;unsigned long v=strtoul(s,&end,0);
 if(errno || !*s || *end || v>UINT32_MAX)die("invalid uint32 number");
 return (uint32_t)v;
}
int main(int argc,char **argv) {
 const char *uio=NULL,*lab=NULL,*firmware=NULL,*op="echo";uint32_t payload[4]={0},count=1,bytes=0;double seconds=5;
 static const struct option opts[]={{"uio",1,0,'u'},{"lab-uio",1,0,'l'},{"firmware",1,0,'f'},{"op",1,0,'o'},{"data",1,0,'d'},{"count",1,0,'n'},{"timeout",1,0,'t'},{"selftest",0,0,'s'},{0,0,0,0}};
 int c;
 while((c=getopt_long(argc,argv,"",opts,0))!=-1)switch(c) {
  case 'u':uio=optarg;break;case 'l':lab=optarg;break;case 'f':firmware=optarg;break;case 'o':op=optarg;break;
  case 'd': { char *save,*p=strtok_r(optarg,",",&save);while(p) { if(bytes==16)die("payload exceeds 16 bytes");payload[bytes/4]=number(p);bytes+=4;p=strtok_r(NULL,",",&save); }break; }
  case 'n':count=number(optarg);break;case 't':seconds=number(optarg);break;
  case 's': { tmro_ipc_message m={{0}};m.word[8]=tmro_ipc_crc(&m);if(m.word[8]!=0x190a55adu || !tmro_ipc_valid(&m,0))die("CRC reference mismatch");m.word[4]^=1;if(tmro_ipc_valid(&m,0))die("CRC corruption missed");puts("IPC_SELFTEST_PASS");return 0; }
  default:return 2;
 }
 if(!uio || !count || seconds<=0 || optind!=argc)die("use --uio DEVICE [--op echo|sum|status --data 1,2 --count N] [--lab-uio DEVICE --firmware RV32.bin]");
 uint32_t operation=!strcmp(op,"echo")?IPC_OP_ECHO:!strcmp(op,"sum")?IPC_OP_SUM:!strcmp(op,"status")?IPC_OP_STATUS:0;
 if(!operation)die("unknown operation");
 if(firmware && !lab)die("--firmware requires --lab-uio");
 /* Acquire the application endpoint before touching the loader or CPU state. */
 struct device d=open_device(uio);
 if(read_reg(&d,0)!=IPC_ID || read_reg(&d,4)!=IPC_ABI)die("wrong IPC ID/ABI");
 /* Invalidate queued old commands BEFORE a new firmware image can run. */
 write_reg(&d,IPC_NEW_SESSION,IPC_SESSION_KEY);
 if(firmware)load_firmware(lab,firmware,seconds);
 /* Host SYNC comes after verified launch, so the new service cannot consume stale work. */
 uint32_t epoch=read_reg(&d,IPC_EPOCH);
 write_reg(&d,IPC_SYNC,epoch);write_reg(&d,IPC_IRQ_ENABLE,1);
 wait_mask(&d,IPC_STATUS,1,1,seconds);
 for(uint32_t seq=1;;seq++) {
  tmro_ipc_message m={{0}};m.word[0]=epoch;m.word[1]=seq;m.word[2]=operation;m.word[3]=bytes;
  for(unsigned i=0;i<4;i++)m.word[4+i]=payload[i];
  m.word[8]=tmro_ipc_crc(&m);
  wait_mask(&d,IPC_STATUS,2,2,seconds);
  if(read_reg(&d,IPC_EPOCH)!=epoch)die("session changed; outstanding command outcome requires reconciliation");
  for(unsigned i=0;i<IPC_WORDS;i++)write_reg(&d,IPC_TX+4*i,m.word[i]);
  write_reg(&d,IPC_PUSH,epoch);
  if(read_reg(&d,IPC_EPOCH)!=epoch || read_reg(&d,IPC_ERRORS))die("request rejected or session changed; command not replayed");
  double end=now()+seconds;
  while(!(read_reg(&d,IPC_STATUS)&4)) { if(read_reg(&d,IPC_EPOCH)!=epoch)die("TMR reset/session changed; command not replayed");if(now()>end)die("reply timeout; command not replayed");nap(); }
  for(unsigned i=0;i<IPC_WORDS;i++)m.word[i]=read_reg(&d,IPC_RX+4*i);
  if(read_reg(&d,IPC_EPOCH)!=epoch)die("session changed while reading reply");
  if(!tmro_ipc_valid(&m,epoch) || m.word[1]!=seq || m.word[2]!=(operation|IPC_RESPONSE))die("invalid CRC/sequence/operation or firmware error reply");
  if(operation==IPC_OP_ECHO && (m.word[3]!=bytes || memcmp(&m.word[4],payload,sizeof(payload))))die("echo oracle mismatch");
  if(operation==IPC_OP_SUM) { uint32_t expected=0;for(unsigned i=0;i<bytes/4;i++)expected+=payload[i];if(m.word[3]!=4 || m.word[4]!=expected)die("sum oracle mismatch"); }
  write_reg(&d,IPC_ACK_SEQ,seq);write_reg(&d,IPC_POP,epoch);
  if(read_reg(&d,IPC_EPOCH)!=epoch || read_reg(&d,IPC_ERRORS))die("session changed or endpoint error");
  printf("{\"epoch\":%"PRIu32",\"sequence\":%"PRIu32",\"operation\":%"PRIu32",\"length\":%"PRIu32",\"data\":[%"PRIu32",%"PRIu32",%"PRIu32",%"PRIu32"],\"verified\":true}\n",epoch,seq,operation,m.word[3],m.word[4],m.word[5],m.word[6],m.word[7]);
  if(seq==count)break;
 }
 munmap((void *)d.reg,4096);close(d.fd);return 0;
}
