#define _POSIX_C_SOURCE 200809L
#include <errno.h>
#include <fcntl.h>
#include <getopt.h>
#include <inttypes.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

static volatile uint32_t *regs;
static volatile sig_atomic_t stop;
static void stopped(int sig){(void)sig;stop=1;}
static void fence_io(void){
#ifdef __riscv
 __asm__ volatile("fence iorw,iorw" ::: "memory");
#else
 __sync_synchronize();
#endif
}
static uint32_t rd(unsigned a){fence_io();uint32_t v=regs[a/4];fence_io();return v;}
static void wr(unsigned a,uint32_t v){fence_io();regs[a/4]=v;fence_io();}
static double now(void){struct timespec t;if(clock_gettime(CLOCK_MONOTONIC,&t))exit(2);return t.tv_sec+t.tv_nsec/1e9;}
static void nap(void){struct timespec t={0,1000000};nanosleep(&t,NULL);}
static void die(const char *s){perror(s);exit(2);}
static void write_all(int fd,const void *buf,size_t n){const char *p=buf;while(n){ssize_t k=write(fd,p,n);if(k<0){if(errno==EINTR)continue;die("write");}p+=k;n-=(size_t)k;}}
static int until(unsigned a,uint32_t mask,uint32_t value,double seconds){double end=now()+seconds;do{if((rd(a)&mask)==value)return 0;nap();}while(!stop && now()<end);return -1;}
static int memop(uint32_t addr,uint32_t data,int read_op,uint32_t *result){
 wr(0xb0,addr);wr(0xb4,data);wr(0xb8,(uint32_t)read_op);
 if(until(0xbc,1,0,2) || (rd(0xbc)&6)!=2)return -1;
 if(result)*result=rd(0xc0);
 return 0;
}
static int load_image(const char *file,int directory){
 int f=open(file,O_RDONLY);if(f<0)die("firmware open");struct stat s;if(fstat(f,&s))die("firmware stat");
 if(s.st_size<1 || s.st_size>65536){fprintf(stderr,"firmware must fit 64 KiB ITCM\n");return -1;}
 size_t n=(size_t)s.st_size;unsigned char *b=calloc(1,(n+3)&~(size_t)3);if(!b)die("alloc");
 size_t got=0;while(got<n){ssize_t k=read(f,b+got,n-got);if(k<=0)die("firmware read");got+=(size_t)k;}close(f);
 int copy=openat(directory,"dut.bin",O_WRONLY|O_CREAT|O_EXCL,0660);if(copy<0)die("firmware copy");write_all(copy,b,n);if(fsync(copy))die("firmware fsync");close(copy);
 wr(0xc4,1);if(until(0xc4,3,3,5)){fprintf(stderr,"DUT did not reach quiet\n");free(b);return -1;}
 for(size_t i=0;i<n;i+=4){uint32_t w=0,actual;for(unsigned j=0;j<4;j++)w|=(uint32_t)b[i+j]<<(8*j);
  if(memop((uint32_t)i,w,0,NULL)||memop((uint32_t)i,0,1,&actual)||actual!=w){fprintf(stderr,"ITCM verification failed at %zu\n",i);free(b);return -1;}}
 // RF markers survive a pipeline reset. Choose a new boot value that cannot
 // equal the held old marker, so a subsequent trial cannot accept stale READY.
 uint32_t old_boot=rd(0x54),seed=old_boot<UINT32_MAX-2?old_boot+1:0;
 if(memop(0x10000,seed,0,NULL)){free(b);return -1;}
 free(b);wr(0xc8,0x80000000);wr(0xc4,2);
 if(until(0x54,UINT32_MAX,seed+1,10) || until(0x50,UINT32_MAX,0x1234,10)){
  fprintf(stderr,"fresh DUT boot/ready handshake absent\n");return -1;
 }
 return 0;
}
static unsigned number(const char *s){char *e;errno=0;unsigned long n=strtoul(s,&e,0);if(errno||*e||n>UINT32_MAX){fprintf(stderr,"invalid number %s\n",s);exit(2);}return (unsigned)n;}
static uint32_t csr_mask(unsigned address){
 switch(address){
 case 0x300:return 0x88;case 0x304:case 0x344:return 0x888;
 case 0x305:case 0x340:case 0x343:case 0xb00:case 0xb80:case 0xb02:case 0xb82:return UINT32_MAX;
 case 0x341:return 0xfffffffeu;case 0x342:return 0x8000000fu;
 case 0xbff:return 7;case 0xbfe:return 3;case 0xbfd:case 0xbf0:return 1;default:return 0;
 }
}
int main(int argc,char **argv){
 const char *device="/dev/uio0",*out=NULL,*image=NULL;
 unsigned domain=0,address=0x340,address2=0x340,mask=0,mask2=0;int explicit_mask=0,explicit_mask2=0;
 unsigned core=0,reg=21,bit=3,core2=1,bit2=4,gap=8,trigger=1,trial=1,cycles=1000000,irq_trigger=0,sample=0;
 int count=1,no_fault=0,launch_existing=0;double seconds=2;int opt;
 while((opt=getopt(argc,argv,"u:o:l:c:r:b:C:B:g:t:i:T:s:p:INLd:a:A:M:K:"))!=-1)switch(opt){
  case 'd':domain=number(optarg);break;case 'a':address=number(optarg);break;case 'A':address2=number(optarg);break;case 'M':mask=number(optarg);explicit_mask=1;break;case 'K':mask2=number(optarg);explicit_mask2=1;break;
  case 'u':device=optarg;break;case 'o':out=optarg;break;case 'l':image=optarg;break;
  case 'c':core=number(optarg);break;case 'r':reg=number(optarg);break;case 'b':bit=number(optarg);break;
  case 'C':core2=number(optarg);count=2;break;case 'B':bit2=number(optarg);break;case 'g':gap=number(optarg);break;
  case 't':trigger=number(optarg);break;case 'i':trial=number(optarg);break;case 'T':cycles=number(optarg);break;
  case 's':{char *end;seconds=strtod(optarg,&end);if(*end||!(seconds>0&&seconds<3600))return 2;}break;
  case 'p':sample=number(optarg);break;case 'I':irq_trigger=1;break;case 'N':no_fault=1;break;case 'L':launch_existing=1;break;default:return 2;}
 if(launch_existing && image){fprintf(stderr,"-L cannot be combined with -l\n");return 2;}
 if(no_fault && count==2){fprintf(stderr,"-N cannot be combined with -C\n");return 2;}
 if(no_fault)count=0;
 if(!out || domain>3 || (domain>=2 && (trigger!=0 || irq_trigger)) || core>2 || core2>2 || reg==0 || reg>31 || bit>31 || bit2>31 || trigger>2 || cycles==0){
  fprintf(stderr,"usage: tmro_collect -u /dev/uioN -o NEW_DIR [-l DUT.bin | -L] [-N | -c CORE -r GPR -b BIT] [-C SECOND_CORE -B BIT -g DELAY] [-d 0|1|2|3 -a ADDRESS -A SECOND_ADDRESS -M MASK -K SECOND_MASK] [-t 0|1|2 -I -T DUT_CYCLES -s HOST_SECONDS]\n");return 2;}
 if(!explicit_mask)mask=1u<<bit;
 if(!explicit_mask2)mask2=1u<<bit2;
 if(count && domain==0 && (!mask || (count==2 && !mask2)))return 2;
 if(count && domain==1 && (!mask || (mask&~csr_mask(address)) || (count==2 && (!mask2 || (mask2&~csr_mask(address2))))))return 2;
 if(domain>=2 && (address>65532 || address2>65532 || (address&3) || (address2&3)))return 2;
 signal(SIGINT,stopped);signal(SIGTERM,stopped);
 int u=open(device,O_RDWR|O_SYNC);if(u<0)die("UIO open");
 if(flock(u,LOCK_EX|LOCK_NB))die("UIO already in use");
 void *map=mmap(NULL,4096,PROT_READ|PROT_WRITE,MAP_SHARED,u,0);if(map==MAP_FAILED)die("UIO mmap");regs=map;
 if(rd(0)!=0x54464931 || rd(4)!=0x10000){fprintf(stderr,"wrong TMR lab ID/ABI; refusing MMIO writes\n");return 2;}
 if((rd(0xcc)&15)!=15){fprintf(stderr,"required F-7 RF/CSR/TCM/watchdog capabilities absent; refusing MMIO writes\n");return 2;}
 if(domain && (rd(0xcc)&(domain==1?4u:8u))==0){fprintf(stderr,"required CSR/TCM capability absent\n");return 2;}
 if(mkdir(out,0770))die("output must be new");
 int directory=open(out,O_RDONLY|O_DIRECTORY);if(directory<0)die("directory");
 int events=openat(directory,"events.bin",O_WRONLY|O_CREAT|O_EXCL,0660);if(events<0)die("events file");
 int failed=0;unsigned records=0;int fresh_job=0;uint32_t initial_boot=0;
 wr(8,2);wr(0x70,0);wr(0x78,0);wr(0xd0,0);
 if(image && load_image(image,directory))failed=1;
 if(launch_existing){
  uint32_t previous=0;wr(0xc4,1);
  if(until(0xc4,3,3,5)||memop(0x10000,0,1,&previous))failed=1;
  else {wr(0xc4,2);if(until(0x54,UINT32_MAX,previous+1,10))failed=1;}
 }
 if(!failed && domain<2 && until(0x50,UINT32_MAX,0x1234,10)){fprintf(stderr,"DUT ready marker absent\n");failed=1;}
 if(!failed && domain>=2){wr(0xc4,1);if(until(0xc4,3,3,5))failed=1;}
 if(!failed){
  wr(0xd0,domain);wr(0xd4,address);wr(0xd8,address2);
  if(domain>=2 && until(0xc4,3,3,5))failed=1;
 }
 if(!failed){
  wr(8,2);wr(0x70,0);wr(8,4);wr(0x78,1);wr(0x10,(unsigned)count|(trigger<<2));wr(0x14,cycles);wr(0x18,sample);wr(0x1c,trial);
  wr(0x20,(reg<<8)|core);wr(0x24,mask);wr(0x28,0);
  wr(0x30,(reg<<8)|core2);wr(0x34,mask2);wr(0x38,gap);wr(8,1);
  initial_boot=rd(0x54);
  if(irq_trigger)wr(0x70,1);
  double end=now()+seconds;
  do {
   if(irq_trigger && (rd(0x58)&1))wr(0x70,0);
   if(count==2 && irq_trigger && !fresh_job && rd(0x54)>initial_boot && rd(0x50)==0x1234 && !(rd(0x58)&64)){
    wr(0x70,1);fresh_job=1;
   }
   unsigned batch=0;
   while(rd(0x48) && !stop && now()<end && batch++<1024){
    uint32_t words[8];for(unsigned j=0;j<8;j++)words[j]=rd(0x80+4*j);
    unsigned char bytes[32];for(unsigned j=0;j<8;j++)for(unsigned k=0;k<4;k++)bytes[j*4+k]=(unsigned char)(words[j]>>(8*k));
    write_all(events,bytes,32);wr(0xa0,1);records++;
    if((records&31)==0 && fdatasync(events))die("event sync");
   }
   if(rd(0xc)&8)failed=1;
   nap();
  }while(!stop && now()<end);
 }
 wr(0x78,0);wr(0x70,0);
 // Restore normal TCM arbitration before the majority snapshot.
 if(!(rd(12)&1))wr(0xd0,0);
 while(rd(0x48)){
  uint32_t words[8];unsigned char bytes[32];for(unsigned j=0;j<8;j++)words[j]=rd(0x80+4*j);
  for(unsigned j=0;j<8;j++)for(unsigned k=0;k<4;k++)bytes[j*4+k]=(unsigned char)(words[j]>>(8*k));
  write_all(events,bytes,32);wr(0xa0,1);records++;
 }
 uint32_t status=rd(12),dropped=rd(76);
 if((status&7)!=2 || ((status>>10)&3)!=(unsigned)count || dropped)failed=1;
 // Read a majority-voted PI signature only after the observation window.
 // This is separate from the event timestamps and is not a per-replica dump.
 if(domain<2 && (rd(0x58)&(1u<<18))){
  wr(0xc4,1);
  if(until(0xc4,3,3,2))failed=1;
  else {
   int signature=openat(directory,"memory.csv",O_WRONLY|O_CREAT|O_EXCL,0660);if(signature<0)die("signature");
   const char header[]="offset,value\n";write_all(signature,header,sizeof(header)-1);
   for(unsigned i=0;i<66;i++){
    uint32_t address=i<32?0x100+i*4:i<64?0x300+(i-32)*4:i==64?0x200:0x204;
    uint32_t value;if(memop(0x10000|address,0,1,&value)){failed=1;break;}
    char line[64];int length=snprintf(line,sizeof line,"%08x,%08x\n",address,value);write_all(signature,line,(size_t)length);
   }
   if(fsync(signature))die("signature fsync");
   close(signature);
  }
 }
 // Stop future injection after collection, retaining already captured events.
 if(status&1)wr(8,2);
 if(fsync(events))die("event fsync");
 close(events);
 int meta=openat(directory,"metadata.json",O_WRONLY|O_CREAT|O_EXCL,0660);if(meta<0)die("metadata");
 char json[1024];int n=snprintf(json,sizeof json,"{\"abi\":65536,\"domain\":%u,\"address\":%u,\"second_address\":%u,\"mask\":%u,\"second_mask\":%u,\"trial\":%u,\"records\":%u,\"status\":%u,\"dropped\":%u,\"requested_count\":%d,\"core\":%u,\"register\":%u,\"bit\":%u,\"second_core\":%u,\"second_bit\":%u,\"initial_boot\":%u,\"final_boot\":%u,\"delay_after_ack\":%u,\"trigger\":%u,\"fresh_job_triggered\":%s,\"host_interrupted\":%s,\"acquisition_valid\":%s,\"dut_functional_pass\":null}\n",domain,address,address2,mask,mask2,trial,records,status,dropped,count,core,reg,bit,core2,bit2,initial_boot,rd(0x54),gap,trigger,fresh_job?"true":"false",stop?"true":"false",(!failed&&!stop)?"true":"false");
 if(n<0 || (size_t)n>=sizeof json)die("metadata length");
 write_all(meta,json,(size_t)n);if(fsync(meta))die("metadata sync");close(meta);if(fsync(directory))die("directory sync");
 close(directory);munmap(map,4096);close(u);
 printf("%s records=%u status=0x%08x dropped=%u\n",failed?"INVALID":"CAPTURED",records,status,dropped);
 return failed||stop?1:0;
}
