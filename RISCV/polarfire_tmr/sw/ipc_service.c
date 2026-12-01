/* F-8 reference service: bounded, nonblocking request/reply; not a flight controller. */
#include "tmro_ipc_protocol.h"
static uint32_t rd(unsigned off) { uint32_t v=*(volatile uint32_t *)(IPC_CPU_BASE+off);tmro_ipc_fence();return v; }
static void wr(unsigned off,uint32_t v) { tmro_ipc_fence();*(volatile uint32_t *)(IPC_CPU_BASE+off)=v;tmro_ipc_fence(); }
static void error_reply(tmro_ipc_message *m,uint32_t code) {
 m->word[2]=(m->word[2]&0x3fffffffu)|IPC_ERROR_RESPONSE;m->word[3]=4;
 m->word[4]=code;for(unsigned i=5;i<8;i++)m->word[i]=0;
}
int main(void) {
 uint32_t epoch=0,last=0,executed=0;
 /* Qualified boot ACK also releases a full-system fail-safe restart. */
 *(volatile uint32_t *)0x10012004u=0;
 *(volatile uint32_t *)0x10012000u=1;
 *(volatile uint32_t *)0x10012034u=0x53414645u;
 for(;;) {
  __asm__ volatile("addi s6,s5,0" ::: "s6");
  uint32_t current=rd(IPC_EPOCH);
  if(current!=epoch) { epoch=current;last=0;executed=0;wr(IPC_SYNC,epoch);wr(IPC_IRQ_ENABLE,1); }
  uint32_t status=rd(IPC_STATUS);
  if((status&7u)!=7u)continue; /* RX present and response queue has room. */
  tmro_ipc_message m;
  for(unsigned i=0;i<IPC_WORDS;i++)m.word[i]=rd(IPC_RX+4*i);
  if(rd(IPC_EPOCH)!=epoch)continue;
  wr(IPC_ACK_SEQ,m.word[1]);wr(IPC_POP,epoch);
  uint32_t error=0;
  if(!tmro_ipc_valid(&m,epoch))error=IPC_ERR_CRC;
  else if(m.word[1]==0 || m.word[1]<=last)error=IPC_ERR_SEQUENCE;
  else {
   last=m.word[1];
   if((m.word[2]==IPC_OP_SUM && (m.word[3]&3u)) || (m.word[2]==IPC_OP_STATUS && m.word[3]!=0))error=IPC_ERR_LENGTH;
   else if(m.word[2]==IPC_OP_SUM) {
    uint32_t sum=0;for(unsigned i=0;i<m.word[3]/4;i++)sum+=m.word[4+i];
    m.word[3]=4;m.word[4]=sum;for(unsigned i=5;i<8;i++)m.word[i]=0;executed++;
   } else if(m.word[2]==IPC_OP_ECHO)executed++;
   else if(m.word[2]==IPC_OP_STATUS) {
    m.word[3]=4;m.word[4]=executed;for(unsigned i=5;i<8;i++)m.word[i]=0;
   } else error=IPC_ERR_COMMAND;
  }
  if(error)error_reply(&m,error);else m.word[2]|=IPC_RESPONSE;
  m.word[0]=epoch;m.word[8]=tmro_ipc_crc(&m);
  /* A session change invalidates old replies. Never automatically replay work. */
  if(rd(IPC_EPOCH)!=epoch)continue;
  for(unsigned i=0;i<IPC_WORDS;i++)wr(IPC_TX+4*i,m.word[i]);
  wr(IPC_PUSH,epoch);
 }
}
