ifneq ($(KERNELRELEASE),)
obj-m += tmro_uio.o
else
CC ?= cc
CFLAGS ?= -O2 -Wall -Wextra -Werror -std=c11
all: tmro_collect tmro_ipc_client
tmro_collect: tmro_collect.c
	$(CC) $(CFLAGS) $< -o $@
tmro_ipc_client: tmro_ipc_client.c ../include/tmro_ipc_protocol.h
	$(CC) $(CFLAGS) -I../include $< -o $@
clean:
	rm -f tmro_collect tmro_ipc_client
module:
	$(MAKE) -C $(KDIR) M=$(CURDIR) modules
.PHONY: all clean module
endif
