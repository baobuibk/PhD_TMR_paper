// Package e203_in_out_pkg: core output/input structs compared by the TMR voter.

`include "e203_defines.v"

package e203_in_out_pkg;

typedef struct packed {
    logic [`E203_PC_SIZE-1:0]          pc_rtvec               ;
    logic [`E203_HART_ID_W-1:0]        core_mhartid           ;
    logic                              dbg_irq_r              ;
    logic                              lcl_irq_r              ;
    logic                              ext_irq_r              ;
    logic                              sft_irq_r              ;
    logic                              tmr_irq_r              ;
    logic                              evt_r                  ;
    logic [31:0]                       dcsr_r                      ;
    logic [`E203_PC_SIZE-1:0]          dpc_r                       ;
    logic [31:0]                       dscratch_r                  ;
    logic                              dbg_mode                    ;
    logic                              dbg_halt_r                  ;
    logic                              dbg_step_r                  ;
    logic                              dbg_ebreakm_r               ;
    logic                              dbg_stopcycle               ;
    logic                              itcm_region_indic           ;
    logic                              dtcm_region_indic           ;
    logic                              ifu2itcm_holdup             ;
    logic                              ifu2itcm_icb_cmd_ready      ;
    logic                              ifu2itcm_icb_rsp_valid      ;
    logic                              ifu2itcm_icb_rsp_err        ;
    logic [`E203_ITCM_DATA_WIDTH-1:0]  ifu2itcm_icb_rsp_rdata      ;
    logic                              lsu2itcm_icb_cmd_ready      ;
    logic                              lsu2itcm_icb_rsp_valid      ;
    logic                              lsu2itcm_icb_rsp_err        ;
    logic                              lsu2itcm_icb_rsp_excl_ok    ;
    logic [`E203_XLEN-1:0]             lsu2itcm_icb_rsp_rdata      ;
    logic                              lsu2dtcm_icb_cmd_ready      ;
    logic                              lsu2dtcm_icb_rsp_valid      ;
    logic                              lsu2dtcm_icb_rsp_err        ;
    logic                              lsu2dtcm_icb_rsp_excl_ok    ;
    logic [`E203_XLEN-1:0]             lsu2dtcm_icb_rsp_rdata      ;
    logic                              ppi_icb_enable              ;
    logic [`E203_ADDR_SIZE-1:0]        ppi_region_indic            ;
    logic                              ppi_icb_cmd_ready           ;
    logic                              ppi_icb_rsp_valid           ;
    logic                              ppi_icb_rsp_err             ;
    logic                              ppi_icb_rsp_excl_ok         ;
    logic [`E203_XLEN-1:0]             ppi_icb_rsp_rdata           ;
    logic                              plic_icb_enable         ;
    logic                              plic_region_indic       ;
    logic                              plic_icb_cmd_ready      ;
    logic                              plic_icb_rsp_valid      ;
    logic                              plic_icb_rsp_err        ;
    logic                              plic_icb_rsp_excl_ok    ;
    logic [`E203_XLEN-1:0]             plic_icb_rsp_rdata      ;

    logic                              clint_icb_enable        ;
    logic                              clint_region_indic      ;
    logic                              clint_icb_cmd_ready     ;
    logic                              clint_icb_rsp_valid     ;
    logic                              clint_icb_rsp_err       ;
    logic                              clint_icb_rsp_excl_ok   ;
    logic [`E203_XLEN-1:0]             clint_icb_rsp_rdata     ;
    logic                              fio_icb_enable          ;
    logic                              fio_region_indic        ;
    logic                              fio_icb_cmd_ready       ;
    logic                              fio_icb_rsp_valid       ;
    logic                              fio_icb_rsp_err         ;
    logic                              fio_icb_rsp_excl_ok     ;
    logic [`E203_XLEN-1:0]             fio_icb_rsp_rdata       ;
    logic                              mem_icb_enable          ;
    logic                              mem_icb_cmd_ready       ;
    logic                              mem_icb_rsp_valid       ;
    logic                              mem_icb_rsp_err         ;
    logic                              mem_icb_rsp_excl_ok     ;
    logic [`E203_XLEN-1:0]             mem_icb_rsp_rdata       ;
    logic                              clk_aon                 ;
    logic                              clk_core_ifu            ;
    logic                              clk_core_exu            ;
    logic                              clk_core_lsu            ;
    logic                              clk_core_biu            ;
    logic                              test_mode               ;
    logic                              rst_n                   ;

 } e203_input_t;

typedef struct packed {

    logic          csr_ena      ;
    logic          csr_wr_en    ;
    logic          csr_rd_en    ;
    logic  [11:0]  csr_idx      ;
    logic  [31:0]  wbck_csr_dat ;
    logic [31:0]                       o_wbck_wdat             ;
    logic [ 4:0]                       o_wbck_rdidx            ;
    logic                              o_wbck_ena              ;
    logic [31:0]                       i_wbck_wdat             ;
    logic [ 4:0]                       i_wbck_rdidx            ;
    logic                              i_wbck_ena              ;
    logic [`E203_PC_SIZE-1:0]          inspect_pc              ;
    logic                              tcm_cgstop              ;
    logic                              core_cgstop             ;
    logic                              tm_stop                 ;
    logic                              ifu_active              ;
    logic                              exu_active              ;
    logic                              lsu_active              ;
    logic                              biu_active              ;
    logic                              core_wfi                ;

    logic [`E203_PC_SIZE-1:0]          cmt_dpc                 ;
    logic                              cmt_dpc_ena             ;
    logic [3-1:0]                      cmt_dcause              ;
    logic                              cmt_dcause_ena          ;

    logic                              wr_dcsr_ena            ;
    logic                              wr_dpc_ena             ;
    logic                              wr_dscratch_ena        ;
    logic [32-1:0]                     wr_csr_nxt             ;

    logic                              ifu2itcm_icb_cmd_valid  ;
    logic [`E203_ITCM_ADDR_WIDTH-1:0]  ifu2itcm_icb_cmd_addr   ;
    logic                              ifu2itcm_icb_rsp_ready  ;

    logic                              lsu2itcm_icb_cmd_valid              ;
    logic [`E203_ITCM_ADDR_WIDTH-1:0]  lsu2itcm_icb_cmd_addr               ;
    logic                              lsu2itcm_icb_cmd_read               ;
    logic [`E203_XLEN-1:0]             lsu2itcm_icb_cmd_wdata              ;
    logic [`E203_XLEN/8-1:0]           lsu2itcm_icb_cmd_wmask              ;
    logic                              lsu2itcm_icb_cmd_lock               ;
    logic                              lsu2itcm_icb_cmd_excl               ;
    logic [1:0]                        lsu2itcm_icb_cmd_size               ;
    logic                              lsu2itcm_icb_rsp_ready              ;

    logic                              lsu2dtcm_icb_cmd_valid              ;
    logic [`E203_DTCM_ADDR_WIDTH-1:0]  lsu2dtcm_icb_cmd_addr               ;
    logic                              lsu2dtcm_icb_cmd_read               ;
    logic [`E203_XLEN-1:0]             lsu2dtcm_icb_cmd_wdata              ;
    logic [`E203_XLEN/8-1:0]           lsu2dtcm_icb_cmd_wmask              ;
    logic                              lsu2dtcm_icb_cmd_lock               ;
    logic                              lsu2dtcm_icb_cmd_excl               ;
    logic [1:0]                        lsu2dtcm_icb_cmd_size               ;
    logic                              lsu2dtcm_icb_rsp_ready              ;

    logic                              ppi_icb_cmd_valid                   ;
    logic [`E203_ADDR_SIZE-1:0]        ppi_icb_cmd_addr                    ;
    logic                              ppi_icb_cmd_read                    ;
    logic [`E203_XLEN-1:0]             ppi_icb_cmd_wdata                   ;
    logic [`E203_XLEN/8-1:0]           ppi_icb_cmd_wmask                   ;
    logic                              ppi_icb_cmd_lock                    ;
    logic                              ppi_icb_cmd_excl                    ;
    logic [1:0]                        ppi_icb_cmd_size                    ;
    logic                              ppi_icb_rsp_ready                   ;

    logic                              plic_icb_cmd_valid                  ;
    logic [`E203_ADDR_SIZE-1:0]        plic_icb_cmd_addr                   ;
    logic                              plic_icb_cmd_read                   ;
    logic [`E203_XLEN-1:0]             plic_icb_cmd_wdata                  ;
    logic [`E203_XLEN/8-1:0]           plic_icb_cmd_wmask                  ;
    logic                              plic_icb_cmd_lock                   ;
    logic                              plic_icb_cmd_excl                   ;
    logic [1:0]                        plic_icb_cmd_size                   ;
    logic                              plic_icb_rsp_ready                  ;

    logic                              clint_icb_cmd_valid                 ;
    logic [`E203_ADDR_SIZE-1:0]        clint_icb_cmd_addr                  ;
    logic                              clint_icb_cmd_read                  ;
    logic [`E203_XLEN-1:0]             clint_icb_cmd_wdata                 ;
    logic [`E203_XLEN/8-1:0]           clint_icb_cmd_wmask                 ;
    logic                              clint_icb_cmd_lock                  ;
    logic                              clint_icb_cmd_excl                  ;
    logic [1:0]                        clint_icb_cmd_size                  ;
    logic                              clint_icb_rsp_ready                 ;

    logic                              fio_icb_cmd_valid                   ;
    logic [`E203_ADDR_SIZE-1:0]        fio_icb_cmd_addr                    ;
    logic                              fio_icb_cmd_read                    ;
    logic [`E203_XLEN-1:0]             fio_icb_cmd_wdata                   ;
    logic [`E203_XLEN/8-1:0]           fio_icb_cmd_wmask                   ;
    logic                              fio_icb_cmd_lock                    ;
    logic                              fio_icb_cmd_excl                    ;
    logic [1:0]                        fio_icb_cmd_size                    ;
    logic                              fio_icb_rsp_ready                   ;

    logic                              mem_icb_cmd_valid                   ;
    logic [`E203_ADDR_SIZE-1:0]        mem_icb_cmd_addr                    ;
    logic                              mem_icb_cmd_read                    ;
    logic [`E203_XLEN-1:0]             mem_icb_cmd_wdata                   ;
    logic [`E203_XLEN/8-1:0]           mem_icb_cmd_wmask                   ;
    logic                              mem_icb_cmd_lock                    ;
    logic                              mem_icb_cmd_excl                    ;
    logic [1:0]                        mem_icb_cmd_size                    ;
    logic [1:0]                        mem_icb_cmd_burst                   ;
    logic [1:0]                        mem_icb_cmd_beat                    ;
    logic                              mem_icb_rsp_ready                   ;
    logic [31:0]                       o_read_csr_dat                      ;

    logic                              hmr_quiet                           ;
    logic [`E203_PC_SIZE-1:0]          hmr_resume_pc                       ;

    logic [`E203_ADDR_SIZE-1:0]        cmt_badaddr                         ;
    logic                              cmt_badaddr_ena                     ;
    logic [`E203_PC_SIZE-1:0]          cmt_epc                             ;
    logic                              cmt_epc_ena                         ;
    logic [`E203_XLEN-1:0]             cmt_cause                           ;
    logic                              cmt_cause_ena                       ;
    logic                              cmt_instret_ena                     ;
    logic                              cmt_status_ena                      ;
    logic                              cmt_mret_ena                        ;

} e203_output_t;
endpackage
