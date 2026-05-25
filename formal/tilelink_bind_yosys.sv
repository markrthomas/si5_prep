// Bind tilelink_ul_props into the bridge for SymbiYosys.
// MAX_OUTSTANDING parameter must match the bridge instance — we route it
// through and tap the internal n_inflight counter for the inflight bound.
bind tilelink_ul_to_axi4lite tilelink_ul_props #(
    .ADDR_W         (ADDR_W),
    .DATA_W         (DATA_W),
    .TL_SRC_W       (TL_SRC_W),
    .TL_SNK_W       (TL_SNK_W),
    .TL_SZ_W        (TL_SZ_W),
    .MAX_OUTSTANDING(MAX_OUTSTANDING)
) tl_props_inst (
    .clk            (clk),
    .rst_n          (rst_n),

    .a_valid        (a_valid),
    .a_ready        (a_ready),
    .a_opcode       (a_opcode),
    .a_param        (a_param),
    .a_size         (a_size),
    .a_source       (a_source),
    .a_address      (a_address),
    .a_mask         (a_mask),
    .a_data         (a_data),

    .d_valid        (d_valid),
    .d_ready        (d_ready),
    .d_opcode       (d_opcode),
    .d_param        (d_param),
    .d_size         (d_size),
    .d_source       (d_source),
    .d_sink         (d_sink),
    .d_denied       (d_denied),
    .d_data         (d_data),

    .awaddr         (awaddr),
    .awprot         (awprot),
    .awvalid        (awvalid),
    .awready        (awready),
    .wdata          (wdata),
    .wstrb          (wstrb),
    .wvalid         (wvalid),
    .wready         (wready),
    .bresp          (bresp),
    .bvalid         (bvalid),
    .bready         (bready),
    .araddr         (araddr),
    .arprot         (arprot),
    .arvalid        (arvalid),
    .arready        (arready),
    .rdata          (rdata),
    .rresp          (rresp),
    .rvalid         (rvalid),
    .rready         (rready),

    .n_inflight     (n_inflight),

    // Bridge internals — exposed for k-induction strengthening. The
    // invariants in the props module tie counters/pointers/FSM state
    // together so induction admits only reachable states.
    .iss_state      (iss_state),
    .req_count      (req_count),
    .resp_count     (resp_count),
    .req_wr_ptr     (req_wr_ptr),
    .req_rd_ptr     (req_rd_ptr),
    .resp_wr_ptr    (resp_wr_ptr),
    .resp_rd_ptr    (resp_rd_ptr),
    .cur_opcode     (cur_opcode),
    .cur_pre_denied (cur_pre_denied)
);
