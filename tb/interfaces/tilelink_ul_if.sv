// TileLink Uncached Lightweight (TL-UL) interface.
//
// Channel A: master → slave request (Get / PutFullData / PutPartialData).
// Channel D: slave → master response (AccessAck / AccessAckData).
//
// Modports:
//   master_mp  — drives a_*, samples d_*
//   slave_mp   — samples a_*, drives d_*
//   monitor_mp — samples everything (passive)
//
// Spec reference: TileLink 1.8.1 §3.2 (channel A) and §3.5 (channel D).
interface tilelink_ul_if #(
    parameter int ADDR_W   = 32,
    parameter int DATA_W   = 32,
    parameter int TL_SRC_W = 4,
    parameter int TL_SNK_W = 1,
    parameter int TL_SZ_W  = 3
)(input logic clk, input logic rst_n);

    // Channel A — request
    logic                    a_valid;
    logic                    a_ready;
    logic [2:0]              a_opcode;   // 0=PutFull 1=PutPartial 4=Get
    logic [2:0]              a_param;    // reserved on TL-UL (must be 0)
    logic [TL_SZ_W-1:0]      a_size;     // log2(bytes); 32-bit word ⇒ 2
    logic [TL_SRC_W-1:0]     a_source;   // master-assigned txn ID
    logic [ADDR_W-1:0]       a_address;
    logic [DATA_W/8-1:0]     a_mask;     // byte enables
    logic [DATA_W-1:0]       a_data;

    // Channel D — response
    logic                    d_valid;
    logic                    d_ready;
    logic [2:0]              d_opcode;   // 0=AccessAck 1=AccessAckData
    logic [1:0]              d_param;    // always 0 on TL-UL
    logic [TL_SZ_W-1:0]      d_size;     // echoed from a_size
    logic [TL_SRC_W-1:0]     d_source;   // echoed from a_source
    logic [TL_SNK_W-1:0]     d_sink;
    logic                    d_denied;   // non-OKAY → 1
    logic [DATA_W-1:0]       d_data;

    modport master_mp (
        input  clk, rst_n, a_ready, d_valid, d_opcode, d_param, d_size,
               d_source, d_sink, d_denied, d_data,
        output a_valid, a_opcode, a_param, a_size, a_source, a_address,
               a_mask, a_data, d_ready
    );

    modport slave_mp (
        input  clk, rst_n, a_valid, a_opcode, a_param, a_size, a_source,
               a_address, a_mask, a_data, d_ready,
        output a_ready, d_valid, d_opcode, d_param, d_size, d_source,
               d_sink, d_denied, d_data
    );

    modport monitor_mp (
        input  clk, rst_n,
               a_valid, a_ready, a_opcode, a_param, a_size, a_source,
               a_address, a_mask, a_data,
               d_valid, d_ready, d_opcode, d_param, d_size, d_source,
               d_sink, d_denied, d_data
    );

endinterface
