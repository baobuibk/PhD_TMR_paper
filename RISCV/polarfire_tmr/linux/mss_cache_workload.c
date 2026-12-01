#define _POSIX_C_SOURCE 200809L
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
// Userspace cache-pressure workload, not an address-specific ECC injector.
int main(void){
 const size_t words=4*1024*1024/sizeof(uint64_t);
 uint64_t *memory=NULL;
 if(posix_memalign((void **)&memory,64,words*sizeof(*memory))){perror("allocation");return 2;}
 if(mlock(memory,words*sizeof(*memory))){perror("mlock");free(memory);return 2;}
 volatile uint64_t *buffer=memory;uint64_t expected=0,actual=0;
 for(size_t i=0;i<words;i++){uint64_t value=(uint64_t)i^UINT64_C(0x55aa33cc11223344);buffer[i]=value;expected+=value;}
 for(size_t i=0;i<words;i++)actual+=buffer[i];
 printf("{\"functional_pass\":%s,\"expected\":\"%016" PRIx64 "\",\"actual\":\"%016" PRIx64 "\",\"bytes\":%zu}\n",actual==expected?"true":"false",expected,actual,words*sizeof(*memory));
 munlock(memory,words*sizeof(*memory));free(memory);return actual!=expected;
}
