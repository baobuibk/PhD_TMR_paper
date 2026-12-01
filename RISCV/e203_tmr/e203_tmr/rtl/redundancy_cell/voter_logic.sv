// Bitwise majority vote of the three core output structs with per-core error flags.

// HMR/TMR portability: do not rely on another source's compilation-unit scope.
`include "e203_defines.v"
import e203_in_out_pkg::*;

`default_nettype none

module voter_logic (
    input  wire e203_output_t i_core0_outputs_core,
    input  wire e203_output_t i_core1_outputs_core,
    input  wire e203_output_t i_core2_outputs_core,
    output e203_output_t    o_majority_output   ,
    output logic [2:0] error_o,
    output wire [2:0] pair_diff
);

`define K19_ICB_QUAL(p) \
    if (!o.p``_icb_cmd_valid) begin \
        q.p``_icb_cmd_addr  = '0; q.p``_icb_cmd_read = '0; q.p``_icb_cmd_wdata = '0; \
        q.p``_icb_cmd_wmask = '0; q.p``_icb_cmd_lock = '0; q.p``_icb_cmd_excl  = '0; \
        q.p``_icb_cmd_size  = '0; \
    end

function automatic e203_output_t qualify (input e203_output_t o);
    e203_output_t q;
    q = o;

    if (!o.o_wbck_ena) begin q.o_wbck_wdat = '0; q.o_wbck_rdidx = '0; end

    if (!o.csr_ena) begin
        q.csr_idx = '0; q.csr_wr_en = '0; q.csr_rd_en = '0; q.wbck_csr_dat = '0;
    end

    if (!o.cmt_dpc_ena)    q.cmt_dpc    = '0;
    if (!o.cmt_dcause_ena) q.cmt_dcause = '0;
    if (!(o.wr_dcsr_ena | o.wr_dpc_ena | o.wr_dscratch_ena)) q.wr_csr_nxt = '0;

    if (!o.ifu2itcm_icb_cmd_valid) q.ifu2itcm_icb_cmd_addr = '0;
    `K19_ICB_QUAL(lsu2itcm)
    `K19_ICB_QUAL(lsu2dtcm)
    `K19_ICB_QUAL(ppi)
    `K19_ICB_QUAL(plic)
    `K19_ICB_QUAL(clint)
    `K19_ICB_QUAL(fio)
    `K19_ICB_QUAL(mem)
    if (!o.mem_icb_cmd_valid) begin q.mem_icb_cmd_burst = '0; q.mem_icb_cmd_beat = '0; end

    if (!o.cmt_badaddr_ena) q.cmt_badaddr = '0;
    if (!o.cmt_epc_ena)     q.cmt_epc     = '0;
    if (!o.cmt_cause_ena)   q.cmt_cause   = '0;
    return q;
endfunction

`undef K19_ICB_QUAL

e203_output_t q_core0, q_core1, q_core2;
assign q_core0 = qualify(i_core0_outputs_core);
assign q_core1 = qualify(i_core1_outputs_core);
assign q_core2 = qualify(i_core2_outputs_core);

logic [111:0] misc_sig_0 ;
logic [17:0] ifu2_sig_0 ;
logic [58:0] lsuitcm_sig_0 ;
logic [58:0] lsudtcm_sig_0 ;
logic [74:0] ppi_sig_0 ;
logic [74:0] plic_sig_0 ;
logic [74:0] clint_sig_0 ;
logic [74:0] fio_sig_0 ;
logic [78:0] mem_sig_0 ;
logic [37:0] wbck_sig_0;
logic [46:0] csr_sig_0;
assign misc_sig_0 = {q_core0.inspect_pc,
                     q_core0.tcm_cgstop,
                     q_core0.core_cgstop    ,
                     q_core0.tm_stop        ,
                   q_core0.ifu_active,
                   q_core0.exu_active,
                   q_core0.lsu_active,
                   q_core0.biu_active,
                   q_core0.core_wfi       ,
                   q_core0.cmt_dpc        ,
                   q_core0.cmt_dpc_ena    ,
                   q_core0.cmt_dcause     ,
                   q_core0.cmt_dcause_ena ,
                   q_core0.wr_dcsr_ena    ,
                   q_core0.wr_dpc_ena     ,
                   q_core0.wr_dscratch_ena,
                   q_core0.wr_csr_nxt
};
assign ifu2_sig_0 = {q_core0.ifu2itcm_icb_cmd_valid,
                   q_core0.ifu2itcm_icb_cmd_addr ,
                   q_core0.ifu2itcm_icb_rsp_ready
};

assign lsuitcm_sig_0 = {q_core0.lsu2itcm_icb_cmd_valid,
                      q_core0.lsu2itcm_icb_cmd_addr ,
                      q_core0.lsu2itcm_icb_cmd_read ,
                      q_core0.lsu2itcm_icb_cmd_wdata,
                      q_core0.lsu2itcm_icb_cmd_wmask,
                      q_core0.lsu2itcm_icb_cmd_lock ,
                      q_core0.lsu2itcm_icb_cmd_excl ,
                      q_core0.lsu2itcm_icb_cmd_size ,
                      q_core0.lsu2itcm_icb_rsp_ready
};
assign lsudtcm_sig_0 = {q_core0.lsu2dtcm_icb_cmd_valid,
                      q_core0.lsu2dtcm_icb_cmd_addr ,
                      q_core0.lsu2dtcm_icb_cmd_read ,
                      q_core0.lsu2dtcm_icb_cmd_wdata,
                      q_core0.lsu2dtcm_icb_cmd_wmask,
                      q_core0.lsu2dtcm_icb_cmd_lock ,
                      q_core0.lsu2dtcm_icb_cmd_excl ,
                      q_core0.lsu2dtcm_icb_cmd_size ,
                      q_core0.lsu2dtcm_icb_rsp_ready
};
assign ppi_sig_0 = {q_core0.ppi_icb_cmd_valid,
                  q_core0.ppi_icb_cmd_addr ,
                  q_core0.ppi_icb_cmd_read ,
                  q_core0.ppi_icb_cmd_wdata,
                  q_core0.ppi_icb_cmd_wmask,
                  q_core0.ppi_icb_cmd_lock ,
                  q_core0.ppi_icb_cmd_excl ,
                  q_core0.ppi_icb_cmd_size ,
                  q_core0.ppi_icb_rsp_ready
};
assign plic_sig_0 = {q_core0.plic_icb_cmd_valid,
                   q_core0.plic_icb_cmd_addr ,
                   q_core0.plic_icb_cmd_read ,
                   q_core0.plic_icb_cmd_wdata,
                   q_core0.plic_icb_cmd_wmask,
                   q_core0.plic_icb_cmd_lock ,
                   q_core0.plic_icb_cmd_excl ,
                   q_core0.plic_icb_cmd_size ,
                   q_core0.plic_icb_rsp_ready
};

assign clint_sig_0 = {q_core0.clint_icb_cmd_valid,
                    q_core0.clint_icb_cmd_addr ,
                    q_core0.clint_icb_cmd_read ,
                    q_core0.clint_icb_cmd_wdata,
                    q_core0.clint_icb_cmd_wmask,
                    q_core0.clint_icb_cmd_lock ,
                    q_core0.clint_icb_cmd_excl ,
                    q_core0.clint_icb_cmd_size ,
                    q_core0.clint_icb_rsp_ready
};

assign fio_sig_0 = {q_core0.fio_icb_cmd_valid,
                   q_core0.fio_icb_cmd_addr ,
                   q_core0.fio_icb_cmd_read ,
                   q_core0.fio_icb_cmd_wdata,
                   q_core0.fio_icb_cmd_wmask,
                   q_core0.fio_icb_cmd_lock ,
                   q_core0.fio_icb_cmd_excl ,
                   q_core0.fio_icb_cmd_size ,
                   q_core0.fio_icb_rsp_ready
};

assign mem_sig_0 = {q_core0.mem_icb_cmd_valid,
                   q_core0.mem_icb_cmd_addr ,
                   q_core0.mem_icb_cmd_read ,
                   q_core0.mem_icb_cmd_wdata,
                   q_core0.mem_icb_cmd_wmask,
                   q_core0.mem_icb_cmd_lock ,
                   q_core0.mem_icb_cmd_excl ,
                   q_core0.mem_icb_cmd_size ,
                   q_core0.mem_icb_cmd_burst ,
                   q_core0.mem_icb_cmd_beat  ,
                   q_core0.mem_icb_rsp_ready
};

assign wbck_sig_0 = {q_core0.o_wbck_wdat,
                     q_core0.o_wbck_rdidx,
                     q_core0.o_wbck_ena
};
assign csr_sig_0 = {q_core0.csr_ena,
                   q_core0.csr_wr_en,
                   q_core0.csr_rd_en,
                   q_core0.csr_idx,
                   q_core0.wbck_csr_dat
};

logic [111:0] misc_sig_1 ;
logic [17:0] ifu2_sig_1 ;
logic [58:0] lsuitcm_sig_1 ;
logic [58:0] lsudtcm_sig_1 ;
logic [74:0] ppi_sig_1 ;
logic [74:0] plic_sig_1 ;
logic [74:0] clint_sig_1 ;
logic [74:0] fio_sig_1 ;
logic [78:0] mem_sig_1 ;
logic [37:0] wbck_sig_1;
logic [46:0] csr_sig_1;

assign misc_sig_1 = {q_core1.inspect_pc,
                     q_core1.tcm_cgstop,
                     q_core1.core_cgstop    ,
                     q_core1.tm_stop        ,
                   q_core1.ifu_active,
                   q_core1.exu_active,
                   q_core1.lsu_active,
                   q_core1.biu_active,
                   q_core1.core_wfi       ,
                   q_core1.cmt_dpc        ,
                   q_core1.cmt_dpc_ena    ,
                   q_core1.cmt_dcause     ,
                   q_core1.cmt_dcause_ena ,
                   q_core1.wr_dcsr_ena    ,
                   q_core1.wr_dpc_ena     ,
                   q_core1.wr_dscratch_ena,
                   q_core1.wr_csr_nxt
};
assign ifu2_sig_1 = {q_core1.ifu2itcm_icb_cmd_valid,
                   q_core1.ifu2itcm_icb_cmd_addr ,
                   q_core1.ifu2itcm_icb_rsp_ready
};

assign lsuitcm_sig_1 = {q_core1.lsu2itcm_icb_cmd_valid,
                      q_core1.lsu2itcm_icb_cmd_addr ,
                      q_core1.lsu2itcm_icb_cmd_read ,
                      q_core1.lsu2itcm_icb_cmd_wdata,
                      q_core1.lsu2itcm_icb_cmd_wmask,
                      q_core1.lsu2itcm_icb_cmd_lock ,
                      q_core1.lsu2itcm_icb_cmd_excl ,
                      q_core1.lsu2itcm_icb_cmd_size ,
                      q_core1.lsu2itcm_icb_rsp_ready
};
assign lsudtcm_sig_1 = {q_core1.lsu2dtcm_icb_cmd_valid,
                      q_core1.lsu2dtcm_icb_cmd_addr ,
                      q_core1.lsu2dtcm_icb_cmd_read ,
                      q_core1.lsu2dtcm_icb_cmd_wdata,
                      q_core1.lsu2dtcm_icb_cmd_wmask,
                      q_core1.lsu2dtcm_icb_cmd_lock ,
                      q_core1.lsu2dtcm_icb_cmd_excl ,
                      q_core1.lsu2dtcm_icb_cmd_size ,
                      q_core1.lsu2dtcm_icb_rsp_ready
};
assign ppi_sig_1 = {q_core1.ppi_icb_cmd_valid,
                  q_core1.ppi_icb_cmd_addr ,
                  q_core1.ppi_icb_cmd_read ,
                  q_core1.ppi_icb_cmd_wdata,
                  q_core1.ppi_icb_cmd_wmask,
                  q_core1.ppi_icb_cmd_lock ,
                  q_core1.ppi_icb_cmd_excl ,
                  q_core1.ppi_icb_cmd_size ,
                  q_core1.ppi_icb_rsp_ready
};
assign plic_sig_1 = {q_core1.plic_icb_cmd_valid,
                   q_core1.plic_icb_cmd_addr ,
                   q_core1.plic_icb_cmd_read ,
                   q_core1.plic_icb_cmd_wdata,
                   q_core1.plic_icb_cmd_wmask,
                   q_core1.plic_icb_cmd_lock ,
                   q_core1.plic_icb_cmd_excl ,
                   q_core1.plic_icb_cmd_size ,
                   q_core1.plic_icb_rsp_ready
};

assign clint_sig_1 = {q_core1.clint_icb_cmd_valid,
                    q_core1.clint_icb_cmd_addr ,
                    q_core1.clint_icb_cmd_read ,
                    q_core1.clint_icb_cmd_wdata,
                    q_core1.clint_icb_cmd_wmask,
                    q_core1.clint_icb_cmd_lock ,
                    q_core1.clint_icb_cmd_excl ,
                    q_core1.clint_icb_cmd_size ,
                    q_core1.clint_icb_rsp_ready
};

assign fio_sig_1 = {q_core1.fio_icb_cmd_valid,
                   q_core1.fio_icb_cmd_addr ,
                   q_core1.fio_icb_cmd_read ,
                   q_core1.fio_icb_cmd_wdata,
                   q_core1.fio_icb_cmd_wmask,
                   q_core1.fio_icb_cmd_lock ,
                   q_core1.fio_icb_cmd_excl ,
                   q_core1.fio_icb_cmd_size ,
                   q_core1.fio_icb_rsp_ready
};

assign mem_sig_1 = {q_core1.mem_icb_cmd_valid,
                   q_core1.mem_icb_cmd_addr ,
                   q_core1.mem_icb_cmd_read ,
                   q_core1.mem_icb_cmd_wdata,
                   q_core1.mem_icb_cmd_wmask,
                   q_core1.mem_icb_cmd_lock ,
                   q_core1.mem_icb_cmd_excl ,
                   q_core1.mem_icb_cmd_size ,
                   q_core1.mem_icb_cmd_burst ,
                   q_core1.mem_icb_cmd_beat ,
                   q_core1.mem_icb_rsp_ready
};

assign wbck_sig_1 = {q_core1.o_wbck_wdat,
                     q_core1.o_wbck_rdidx,
                     q_core1.o_wbck_ena
};
assign csr_sig_1 = {q_core1.csr_ena,
                   q_core1.csr_wr_en,
                   q_core1.csr_rd_en,
                   q_core1.csr_idx,
                   q_core1.wbck_csr_dat
};

logic [111:0] misc_sig_2 ;
logic [17:0] ifu2_sig_2 ;
logic [58:0] lsuitcm_sig_2 ;
logic [58:0] lsudtcm_sig_2 ;
logic [74:0] ppi_sig_2 ;
logic [74:0] plic_sig_2 ;
logic [74:0] clint_sig_2 ;
logic [74:0] fio_sig_2 ;
logic [78:0] mem_sig_2 ;
logic [37:0] wbck_sig_2;
logic [46:0] csr_sig_2;

assign misc_sig_2 = {q_core2.inspect_pc,
                     q_core2.tcm_cgstop,
                     q_core2.core_cgstop    ,
                     q_core2.tm_stop        ,
                   q_core2.ifu_active,
                   q_core2.exu_active,
                   q_core2.lsu_active,
                   q_core2.biu_active,
                   q_core2.core_wfi       ,
                   q_core2.cmt_dpc        ,
                   q_core2.cmt_dpc_ena    ,
                   q_core2.cmt_dcause     ,
                   q_core2.cmt_dcause_ena ,
                   q_core2.wr_dcsr_ena    ,
                   q_core2.wr_dpc_ena     ,
                   q_core2.wr_dscratch_ena,
                   q_core2.wr_csr_nxt
};
assign ifu2_sig_2 = {q_core2.ifu2itcm_icb_cmd_valid,
                   q_core2.ifu2itcm_icb_cmd_addr ,
                   q_core2.ifu2itcm_icb_rsp_ready
};

assign lsuitcm_sig_2 = {q_core2.lsu2itcm_icb_cmd_valid,
                      q_core2.lsu2itcm_icb_cmd_addr ,
                      q_core2.lsu2itcm_icb_cmd_read ,
                      q_core2.lsu2itcm_icb_cmd_wdata,
                      q_core2.lsu2itcm_icb_cmd_wmask,
                      q_core2.lsu2itcm_icb_cmd_lock ,
                      q_core2.lsu2itcm_icb_cmd_excl ,
                      q_core2.lsu2itcm_icb_cmd_size ,
                      q_core2.lsu2itcm_icb_rsp_ready
};
assign lsudtcm_sig_2 = {q_core2.lsu2dtcm_icb_cmd_valid,
                      q_core2.lsu2dtcm_icb_cmd_addr ,
                      q_core2.lsu2dtcm_icb_cmd_read ,
                      q_core2.lsu2dtcm_icb_cmd_wdata,
                      q_core2.lsu2dtcm_icb_cmd_wmask,
                      q_core2.lsu2dtcm_icb_cmd_lock ,
                      q_core2.lsu2dtcm_icb_cmd_excl ,
                      q_core2.lsu2dtcm_icb_cmd_size ,
                      q_core2.lsu2dtcm_icb_rsp_ready
};
assign ppi_sig_2 = {q_core2.ppi_icb_cmd_valid,
                  q_core2.ppi_icb_cmd_addr ,
                  q_core2.ppi_icb_cmd_read ,
                  q_core2.ppi_icb_cmd_wdata,
                  q_core2.ppi_icb_cmd_wmask,
                  q_core2.ppi_icb_cmd_lock ,
                  q_core2.ppi_icb_cmd_excl ,
                  q_core2.ppi_icb_cmd_size ,
                  q_core2.ppi_icb_rsp_ready
};
assign plic_sig_2 = {q_core2.plic_icb_cmd_valid,
                   q_core2.plic_icb_cmd_addr ,
                   q_core2.plic_icb_cmd_read ,
                   q_core2.plic_icb_cmd_wdata,
                   q_core2.plic_icb_cmd_wmask,
                   q_core2.plic_icb_cmd_lock ,
                   q_core2.plic_icb_cmd_excl ,
                   q_core2.plic_icb_cmd_size ,
                   q_core2.plic_icb_rsp_ready
};

assign clint_sig_2 = {q_core2.clint_icb_cmd_valid,
                    q_core2.clint_icb_cmd_addr ,
                    q_core2.clint_icb_cmd_read ,
                    q_core2.clint_icb_cmd_wdata,
                    q_core2.clint_icb_cmd_wmask,
                    q_core2.clint_icb_cmd_lock ,
                    q_core2.clint_icb_cmd_excl ,
                    q_core2.clint_icb_cmd_size ,
                    q_core2.clint_icb_rsp_ready
};

assign fio_sig_2 = {q_core2.fio_icb_cmd_valid,
                   q_core2.fio_icb_cmd_addr ,
                   q_core2.fio_icb_cmd_read ,
                   q_core2.fio_icb_cmd_wdata,
                   q_core2.fio_icb_cmd_wmask,
                   q_core2.fio_icb_cmd_lock ,
                   q_core2.fio_icb_cmd_excl ,
                   q_core2.fio_icb_cmd_size ,
                   q_core2.fio_icb_rsp_ready
};

assign mem_sig_2 = {q_core2.mem_icb_cmd_valid,
                   q_core2.mem_icb_cmd_addr ,
                   q_core2.mem_icb_cmd_read ,
                   q_core2.mem_icb_cmd_wdata,
                   q_core2.mem_icb_cmd_wmask,
                   q_core2.mem_icb_cmd_lock ,
                   q_core2.mem_icb_cmd_excl ,
                   q_core2.mem_icb_cmd_size ,
                   q_core2.mem_icb_cmd_burst ,
                   q_core2.mem_icb_cmd_beat ,
                   q_core2.mem_icb_rsp_ready
};

assign wbck_sig_2 = {q_core2.o_wbck_wdat,
                     q_core2.o_wbck_rdidx,
                     q_core2.o_wbck_ena
};

assign csr_sig_2 = {q_core2.csr_ena,
                   q_core2.csr_wr_en,
                   q_core2.csr_rd_en,
                   q_core2.csr_idx,
                   q_core2.wbck_csr_dat
};
logic [111:0] misc_sig_op ;
logic [17:0] ifu2_sig_op ;
logic [58:0] lsuitcm_sig_op ;
logic [58:0] lsudtcm_sig_op ;
logic [74:0] ppi_sig_op ;
logic [74:0] plic_sig_op ;
logic [74:0] clint_sig_op ;
logic [74:0] fio_sig_op ;
logic [78:0] mem_sig_op ;
logic [37:0] wbck_sig_op;
logic [46:0] csr_sig_op;

logic [2:0] misc_error ;
logic [2:0] ifu2_error ;
logic [2:0] lsuitcm_error ;
logic [2:0] lsudtcm_error ;
logic [2:0] ppi_error ;
logic [2:0] plic_error ;
logic [2:0] clint_error ;
logic [2:0] fio_error ;
logic [2:0] mem_error ;
logic [2:0] wbck_error;
logic [2:0] csr_error;

bitwise_TMR_voter #(
        .DataWidth(47),
        .VoterType( 0 )
) i_csr_voter (
        .a_i        ( csr_sig_0 ),
        .b_i        ( csr_sig_1 ),
        .c_i        ( csr_sig_2 ),
        .majority_o ( csr_sig_op),
        .error_o    ( ),
        .error_cba_o( csr_error )
);

bitwise_TMR_voter #(
        .DataWidth(38),
        .VoterType( 0 )
) i_wbck_voter (
        .a_i        ( wbck_sig_0 ),
        .b_i        ( wbck_sig_1 ),
        .c_i        ( wbck_sig_2 ),
        .majority_o ( wbck_sig_op),
        .error_o    ( ),
        .error_cba_o( wbck_error )
);

bitwise_TMR_voter #(
        .DataWidth(112),
        .VoterType( 0 )
) i_misc_voter (
        .a_i        ( misc_sig_0 ),
        .b_i        ( misc_sig_1 ),
        .c_i        ( misc_sig_2 ),
        .majority_o ( misc_sig_op),
        .error_o    ( ),
        .error_cba_o( misc_error )
);

bitwise_TMR_voter #(
        .DataWidth(18),
        .VoterType( 0 )
) i_ifu2_voter (
        .a_i        ( ifu2_sig_0 ),
        .b_i        ( ifu2_sig_1 ),
        .c_i        ( ifu2_sig_2 ),
        .majority_o ( ifu2_sig_op),
        .error_o    ( ),
        .error_cba_o( ifu2_error )
);

bitwise_TMR_voter #(
        .DataWidth(59),
        .VoterType( 0 )
) i_lsuitcm_voter (
        .a_i        ( lsuitcm_sig_0 ),
        .b_i        ( lsuitcm_sig_1 ),
        .c_i        ( lsuitcm_sig_2 ),
        .majority_o ( lsuitcm_sig_op),
        .error_o    ( ),
        .error_cba_o( lsuitcm_error )
);
bitwise_TMR_voter #(
        .DataWidth( 59),
        .VoterType( 0 )
) i_lsudtcm_voter (
        .a_i        ( lsudtcm_sig_0 ),
        .b_i        ( lsudtcm_sig_1 ),
        .c_i        ( lsudtcm_sig_2 ),
        .majority_o ( lsudtcm_sig_op),
        .error_o    ( ),
        .error_cba_o( lsudtcm_error )
);
bitwise_TMR_voter #(
        .DataWidth( 75),
        .VoterType( 0 )
) i_ppi_voter (
        .a_i        ( ppi_sig_0 ),
        .b_i        ( ppi_sig_1 ),
        .c_i        ( ppi_sig_2 ),
        .majority_o ( ppi_sig_op),
        .error_o    ( ),
        .error_cba_o( ppi_error )
);
bitwise_TMR_voter #(
        .DataWidth( 75),
        .VoterType( 0 )
) i_plic_voter (
        .a_i        ( plic_sig_0 ),
        .b_i        ( plic_sig_1 ),
        .c_i        ( plic_sig_2 ),
        .majority_o ( plic_sig_op),
        .error_o    ( ),
        .error_cba_o( plic_error )
);
bitwise_TMR_voter #(
        .DataWidth( 75),
        .VoterType( 0 )
) i_clint_voter (
        .a_i        ( clint_sig_0 ),
        .b_i        ( clint_sig_1 ),
        .c_i        ( clint_sig_2 ),
        .majority_o ( clint_sig_op),
        .error_o    ( ),
        .error_cba_o( clint_error )
);
bitwise_TMR_voter #(
        .DataWidth( 75),
        .VoterType( 0 )
) i_fio_voter (
        .a_i        ( fio_sig_0 ),
        .b_i        ( fio_sig_1 ),
        .c_i        ( fio_sig_2 ),
        .majority_o ( fio_sig_op),
        .error_o    ( ),
        .error_cba_o( fio_error )
);

bitwise_TMR_voter #(
        .DataWidth( 79),
        .VoterType( 0 )
) i_mem_voter (
        .a_i        ( mem_sig_0 ),
        .b_i        ( mem_sig_1 ),
        .c_i        ( mem_sig_2 ),
        .majority_o ( mem_sig_op),
        .error_o    ( ),
        .error_cba_o( mem_error )
);

localparam int HMR_W = 1 + `E203_PC_SIZE;
localparam int CMT_W = `E203_ADDR_SIZE + 1 + `E203_PC_SIZE + 1 + `E203_XLEN + 4;

logic [HMR_W-1:0] hmr_sig_0, hmr_sig_1, hmr_sig_2, hmr_sig_op;
logic [CMT_W-1:0] cmt_sig_0, cmt_sig_1, cmt_sig_2, cmt_sig_op;

assign hmr_sig_0 = {q_core0.hmr_quiet, q_core0.hmr_resume_pc};
assign hmr_sig_1 = {q_core1.hmr_quiet, q_core1.hmr_resume_pc};
assign hmr_sig_2 = {q_core2.hmr_quiet, q_core2.hmr_resume_pc};

assign cmt_sig_0 = {q_core0.cmt_badaddr, q_core0.cmt_badaddr_ena,
                    q_core0.cmt_epc,     q_core0.cmt_epc_ena,
                    q_core0.cmt_cause,   q_core0.cmt_cause_ena,
                    q_core0.cmt_instret_ena, q_core0.cmt_status_ena,
                    q_core0.cmt_mret_ena};
assign cmt_sig_1 = {q_core1.cmt_badaddr, q_core1.cmt_badaddr_ena,
                    q_core1.cmt_epc,     q_core1.cmt_epc_ena,
                    q_core1.cmt_cause,   q_core1.cmt_cause_ena,
                    q_core1.cmt_instret_ena, q_core1.cmt_status_ena,
                    q_core1.cmt_mret_ena};
assign cmt_sig_2 = {q_core2.cmt_badaddr, q_core2.cmt_badaddr_ena,
                    q_core2.cmt_epc,     q_core2.cmt_epc_ena,
                    q_core2.cmt_cause,   q_core2.cmt_cause_ena,
                    q_core2.cmt_instret_ena, q_core2.cmt_status_ena,
                    q_core2.cmt_mret_ena};

bitwise_TMR_voter #(
        .DataWidth( HMR_W ),
        .VoterType( 0 )
) i_hmr_voter (
        .a_i        ( hmr_sig_0 ),
        .b_i        ( hmr_sig_1 ),
        .c_i        ( hmr_sig_2 ),
        .majority_o ( hmr_sig_op ),
        .error_o    ( ),
        .error_cba_o( )
);

bitwise_TMR_voter #(
        .DataWidth( CMT_W ),
        .VoterType( 0 )
) i_cmt_voter (
        .a_i        ( cmt_sig_0 ),
        .b_i        ( cmt_sig_1 ),
        .c_i        ( cmt_sig_2 ),
        .majority_o ( cmt_sig_op ),
        .error_o    ( ),
        .error_cba_o( )
);

localparam int CMT_MRET    = 0;
localparam int CMT_STATUS  = 1;
localparam int CMT_INSTRET = 2;
localparam int CMT_CAUSEEN = 3;
localparam int CMT_CAUSE   = 4;
localparam int CMT_EPCEN   = CMT_CAUSE + `E203_XLEN;
localparam int CMT_EPC     = CMT_EPCEN + 1;
localparam int CMT_BADEN   = CMT_EPC + `E203_PC_SIZE;
localparam int CMT_BAD     = CMT_BADEN + 1;

assign error_o = misc_error | ifu2_error | lsuitcm_error | lsudtcm_error | ppi_error | plic_error | clint_error | fio_error | mem_error | wbck_error | csr_error ;

assign o_majority_output = '{

    csr_ena            : csr_sig_op[46],
    csr_wr_en          : csr_sig_op[45],
    csr_rd_en          : csr_sig_op[44],
    csr_idx            : csr_sig_op[43:32],
    wbck_csr_dat       : csr_sig_op[31:0],
    o_wbck_wdat        : wbck_sig_op[37:6],
    o_wbck_rdidx       : wbck_sig_op[5:1],
    o_wbck_ena         : wbck_sig_op[0],
    i_wbck_wdat        : wbck_sig_op[37:6],
    i_wbck_rdidx       : wbck_sig_op[5:1],
    i_wbck_ena         : wbck_sig_op[0],
    inspect_pc         : misc_sig_op[111:80],
    tcm_cgstop         : misc_sig_op[79],
    core_cgstop        : misc_sig_op[78],
    tm_stop            : misc_sig_op[77],
    ifu_active         : misc_sig_op[76],
    exu_active         : misc_sig_op[75],
    lsu_active         : misc_sig_op[74],
    biu_active         : misc_sig_op[73],
    core_wfi           : misc_sig_op[72],
    cmt_dpc            : misc_sig_op[71:40],
    cmt_dpc_ena        : misc_sig_op[39],
    cmt_dcause         : misc_sig_op[38:36],
    cmt_dcause_ena     : misc_sig_op[35],
    wr_dcsr_ena        : misc_sig_op[34],
    wr_dpc_ena         : misc_sig_op[33],
    wr_dscratch_ena    : misc_sig_op[32],
    wr_csr_nxt         : misc_sig_op[31:0],
    ifu2itcm_icb_cmd_valid : ifu2_sig_op[17],
    ifu2itcm_icb_cmd_addr  : ifu2_sig_op[16:1],
    ifu2itcm_icb_rsp_ready : ifu2_sig_op[0],
    lsu2itcm_icb_cmd_valid : lsuitcm_sig_op[58],
    lsu2itcm_icb_cmd_addr  : lsuitcm_sig_op[57:42],
    lsu2itcm_icb_cmd_read  : lsuitcm_sig_op[41],
    lsu2itcm_icb_cmd_wdata : lsuitcm_sig_op[40:9],
    lsu2itcm_icb_cmd_wmask : lsuitcm_sig_op[8:5],
    lsu2itcm_icb_cmd_lock  : lsuitcm_sig_op[4],
    lsu2itcm_icb_cmd_excl  : lsuitcm_sig_op[3],
    lsu2itcm_icb_cmd_size  : lsuitcm_sig_op[2:1],
    lsu2itcm_icb_rsp_ready : lsuitcm_sig_op[0],
    lsu2dtcm_icb_cmd_valid : lsudtcm_sig_op[58],
    lsu2dtcm_icb_cmd_addr  : lsudtcm_sig_op[57:42],
    lsu2dtcm_icb_cmd_read  : lsudtcm_sig_op[41],
    lsu2dtcm_icb_cmd_wdata : lsudtcm_sig_op[40:9],
    lsu2dtcm_icb_cmd_wmask : lsudtcm_sig_op[8:5],
    lsu2dtcm_icb_cmd_lock  : lsudtcm_sig_op[4],
    lsu2dtcm_icb_cmd_excl  : lsudtcm_sig_op[3],
    lsu2dtcm_icb_cmd_size  : lsudtcm_sig_op[2:1],
    lsu2dtcm_icb_rsp_ready : lsudtcm_sig_op[0],
    ppi_icb_cmd_valid      : ppi_sig_op[74],
    ppi_icb_cmd_addr       : ppi_sig_op[73:42],
    ppi_icb_cmd_read       : ppi_sig_op[41],
    ppi_icb_cmd_wdata      : ppi_sig_op[40:9],
    ppi_icb_cmd_wmask      : ppi_sig_op[8:5],
    ppi_icb_cmd_lock       : ppi_sig_op[4],
    ppi_icb_cmd_excl       : ppi_sig_op[3],
    ppi_icb_cmd_size       : ppi_sig_op[2:1],
    ppi_icb_rsp_ready      : ppi_sig_op[0],
    plic_icb_cmd_valid     : plic_sig_op[74],
    plic_icb_cmd_addr      : plic_sig_op[73:42],
    plic_icb_cmd_read      : plic_sig_op[41],
    plic_icb_cmd_wdata     : plic_sig_op[40:9],
    plic_icb_cmd_wmask     : plic_sig_op[8:5],
    plic_icb_cmd_lock      : plic_sig_op[4],
    plic_icb_cmd_excl      : plic_sig_op[3],
    plic_icb_cmd_size      : plic_sig_op[2:1],
    plic_icb_rsp_ready     : plic_sig_op[0],
    clint_icb_cmd_valid    : clint_sig_op[74],
    clint_icb_cmd_addr     : clint_sig_op[73:42],
    clint_icb_cmd_read     : clint_sig_op[41],
    clint_icb_cmd_wdata    : clint_sig_op[40:9],
    clint_icb_cmd_wmask    : clint_sig_op[8:5],
    clint_icb_cmd_lock     : clint_sig_op[4],
    clint_icb_cmd_excl     : clint_sig_op[3],
    clint_icb_cmd_size     : clint_sig_op[2:1],
    clint_icb_rsp_ready    : clint_sig_op[0],
    fio_icb_cmd_valid      : fio_sig_op[74],
    fio_icb_cmd_addr       : fio_sig_op[73:42],
    fio_icb_cmd_read       : fio_sig_op[41],
    fio_icb_cmd_wdata      : fio_sig_op[40:9],
    fio_icb_cmd_wmask      : fio_sig_op[8:5],
    fio_icb_cmd_lock       : fio_sig_op[4],
    fio_icb_cmd_excl       : fio_sig_op[3],
    fio_icb_cmd_size       : fio_sig_op[2:1],
    fio_icb_rsp_ready      : fio_sig_op[0],
    mem_icb_cmd_valid      : mem_sig_op[78],
    mem_icb_cmd_addr       : mem_sig_op[77:46],
    mem_icb_cmd_read       : mem_sig_op[45],
    mem_icb_cmd_wdata      : mem_sig_op[44:13],
    mem_icb_cmd_wmask      : mem_sig_op[12:9],
    mem_icb_cmd_lock       : mem_sig_op[8],
    mem_icb_cmd_excl       : mem_sig_op[7],
    mem_icb_cmd_size       : mem_sig_op[6:5],
    mem_icb_cmd_burst      : mem_sig_op[4:3],
    mem_icb_cmd_beat       : mem_sig_op[2:1],
    mem_icb_rsp_ready      : mem_sig_op[0],
    o_read_csr_dat         : 32'b0,

    hmr_quiet              : hmr_sig_op[HMR_W-1],
    hmr_resume_pc          : hmr_sig_op[`E203_PC_SIZE-1:0],
    cmt_badaddr            : cmt_sig_op[CMT_BAD +: `E203_ADDR_SIZE],
    cmt_badaddr_ena        : cmt_sig_op[CMT_BADEN],
    cmt_epc                : cmt_sig_op[CMT_EPC +: `E203_PC_SIZE],
    cmt_epc_ena            : cmt_sig_op[CMT_EPCEN],
    cmt_cause              : cmt_sig_op[CMT_CAUSE +: `E203_XLEN],
    cmt_cause_ena          : cmt_sig_op[CMT_CAUSEEN],
    cmt_instret_ena        : cmt_sig_op[CMT_INSTRET],
    cmt_status_ena         : cmt_sig_op[CMT_STATUS],
    cmt_mret_ena           : cmt_sig_op[CMT_MRET]
};


// HMR/TMR F-2: pair checks use exactly the qualified voting groups.
assign pair_diff[0] = ({misc_sig_0, ifu2_sig_0, lsuitcm_sig_0, lsudtcm_sig_0, ppi_sig_0, plic_sig_0, clint_sig_0, fio_sig_0, mem_sig_0, wbck_sig_0, csr_sig_0, hmr_sig_0, cmt_sig_0} != {misc_sig_1, ifu2_sig_1, lsuitcm_sig_1, lsudtcm_sig_1, ppi_sig_1, plic_sig_1, clint_sig_1, fio_sig_1, mem_sig_1, wbck_sig_1, csr_sig_1, hmr_sig_1, cmt_sig_1});
assign pair_diff[1] = ({misc_sig_0, ifu2_sig_0, lsuitcm_sig_0, lsudtcm_sig_0, ppi_sig_0, plic_sig_0, clint_sig_0, fio_sig_0, mem_sig_0, wbck_sig_0, csr_sig_0, hmr_sig_0, cmt_sig_0} != {misc_sig_2, ifu2_sig_2, lsuitcm_sig_2, lsudtcm_sig_2, ppi_sig_2, plic_sig_2, clint_sig_2, fio_sig_2, mem_sig_2, wbck_sig_2, csr_sig_2, hmr_sig_2, cmt_sig_2});
assign pair_diff[2] = ({misc_sig_1, ifu2_sig_1, lsuitcm_sig_1, lsudtcm_sig_1, ppi_sig_1, plic_sig_1, clint_sig_1, fio_sig_1, mem_sig_1, wbck_sig_1, csr_sig_1, hmr_sig_1, cmt_sig_1} != {misc_sig_2, ifu2_sig_2, lsuitcm_sig_2, lsudtcm_sig_2, ppi_sig_2, plic_sig_2, clint_sig_2, fio_sig_2, mem_sig_2, wbck_sig_2, csr_sig_2, hmr_sig_2, cmt_sig_2});

endmodule

`default_nettype wire
