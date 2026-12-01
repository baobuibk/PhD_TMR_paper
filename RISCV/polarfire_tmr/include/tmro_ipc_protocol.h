#ifndef TMRO_IPC_PROTOCOL_H
#define TMRO_IPC_PROTOCOL_H
#include <stdint.h>
#define IPC_ID 0x54495043u
#define IPC_ABI 0x00010000u
#define IPC_WORDS 9u
#define IPC_PAYLOAD_BYTES 16u
#define IPC_CPU_BASE 0x10012800u
#define IPC_ID_REG 0x00u
#define IPC_ABI_REG 0x04u
#define IPC_EPOCH 0x08u
#define IPC_STATUS 0x0cu
#define IPC_SYNC 0x10u
#define IPC_IRQ_ENABLE 0x14u
#define IPC_PUSH 0x18u
#define IPC_POP 0x1cu
#define IPC_ACK_SEQ 0x20u
#define IPC_ERRORS 0x24u
#define IPC_NEW_SESSION 0x28u
#define IPC_SESSION_KEY 0x49504352u
#define IPC_TX 0x40u
#define IPC_RX 0x80u
#define IPC_RESPONSE 0x80000000u
#define IPC_ERROR_RESPONSE 0xc0000000u
#define IPC_OP_ECHO 1u
#define IPC_OP_SUM 2u
#define IPC_OP_STATUS 3u
#define IPC_ERR_CRC 1u
#define IPC_ERR_SEQUENCE 2u
#define IPC_ERR_COMMAND 3u
#define IPC_ERR_LENGTH 4u
/* Wire order: epoch, sequence, operation, byte length, 4 payload words, CRC. */
typedef struct { uint32_t word[IPC_WORDS]; } tmro_ipc_message;
static inline uint32_t tmro_ipc_crc(const tmro_ipc_message *m) {
 uint32_t crc=0xffffffffu;
 for(unsigned i=0;i<8;i++)for(unsigned b=0;b<4;b++) {
  crc^=(m->word[i]>>(8*b))&255u;
  for(unsigned k=0;k<8;k++)crc=(crc>>1)^((0u-(crc&1u))&0xedb88320u);
 }
 return ~crc;
}
static inline int tmro_ipc_valid(const tmro_ipc_message *m,uint32_t epoch) {
 return m->word[0]==epoch && m->word[3]<=IPC_PAYLOAD_BYTES && tmro_ipc_crc(m)==m->word[8];
}
static inline void tmro_ipc_fence(void) {
#ifdef __riscv
 __asm__ volatile("fence iorw,iorw" ::: "memory");
#else
 __sync_synchronize();
#endif
}
#endif
