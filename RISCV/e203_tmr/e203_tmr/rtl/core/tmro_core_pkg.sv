// TMR-oriented control core V1: architectural update and recovery contracts.
// E203-derived RV32IMC; keep independent RF/CSR/trap channels (not an in-order
// retirement stream). Bit widths deliberately match the existing RV32 datapath.
`include "e203_defines.v"
package tmro_core_pkg;
  typedef struct packed {
    logic enable;
    logic write;
    logic read;
    logic [11:0] address;
    logic [31:0] data;
  } csr_channel_t;

  typedef struct packed {
    logic quiesce;
    logic select_restore;
    logic rf_write;
    logic [4:0] rf_address;
    logic [31:0] rf_data;
    csr_channel_t csr;
    logic resume;
    logic [31:0] resume_pc;
  } recovery_cmd_t;

  typedef struct packed {
    logic rf_write;
    logic [4:0] rf_address;
    logic [31:0] rf_data;
    csr_channel_t csr;
    logic [31:0] csr_read_data;
    logic quiet;
    logic [31:0] resume_pc;
    logic [31:0] trap_address;
    logic trap_address_write;
    logic [31:0] trap_epc;
    logic trap_epc_write;
    logic [31:0] trap_cause;
    logic trap_cause_write;
    logic instret;
    logic trap_status_write;
    logic mret;
    // Enable strobes sampled on the corresponding core clock, not a separate
    // ready/valid completion protocol. Controller must keep restore clocks on.
    logic restore_rf_strobe;
    logic restore_csr_strobe;
    logic resume_strobe;
  } observation_t;

`ifdef TMRO_V1
  localparam integer CSR_RESTORE_COUNT = 16;
`else
  localparam integer CSR_RESTORE_COUNT = 21;
`endif
  // One restore address inventory. V1 removes five constant/WARL identity
  // writes; writable state order and live interrupt qualification are retained.
  function automatic logic [11:0] restore_address(input logic [4:0] slot);
    case (slot)
      0: restore_address=12'h300;
      1: restore_address=12'h304;
      2: restore_address=12'h305;
      3: restore_address=12'h340;
      4: restore_address=12'h341;
      5: restore_address=12'h342;
      6: restore_address=12'h343;
      7: restore_address=12'h344;
`ifdef TMRO_V1
      8: restore_address=12'hb00;
      9: restore_address=12'hb80;
      10: restore_address=12'hb02;
      11: restore_address=12'hb82;
      12: restore_address=12'hbff;
      13: restore_address=12'hbfe;
      14: restore_address=12'hbfd;
      15: restore_address=12'hbf0;
`else
      8: restore_address=12'h301;
      9: restore_address=12'hf11;
      10: restore_address=12'hf12;
      11: restore_address=12'hf13;
      12: restore_address=12'hf14;
      13: restore_address=12'hb00;
      14: restore_address=12'hb80;
      15: restore_address=12'hb02;
      16: restore_address=12'hb82;
      17: restore_address=12'hbff;
      18: restore_address=12'hbfe;
      19: restore_address=12'hbfd;
      20: restore_address=12'hbf0;
`endif
      default: restore_address=12'h000;
    endcase
  endfunction
endpackage
