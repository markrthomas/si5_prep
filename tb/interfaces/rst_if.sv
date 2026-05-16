// Reset interface — separate from the AXI data interface to make reset
// a first-class verification concern with its own modport and task.
interface rst_if(input logic clk);
    logic aresetn;

    // Drive synchronous reset for the given number of clock cycles,
    // then release. Caller blocks until reset is deasserted.
    task assert_reset(int unsigned cycles = 5);
        aresetn = 1'b0;
        repeat (cycles) @(posedge clk);
        @(negedge clk);   // release on falling edge to avoid setup violation
        aresetn = 1'b1;
    endtask

    // Single-cycle glitch reset — shortest possible reset pulse.
    task glitch_reset();
        assert_reset(1);
    endtask

    modport ctrl_mp(output aresetn, import assert_reset, import glitch_reset);

endinterface
