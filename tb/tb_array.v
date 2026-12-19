`timescale 1ns/1ps

// =====================================================================
// Testbench for systolic_array against NumPy golden vectors.
//
// array_checker : one array of size N. For each test set it
//     1. reads weights / activations / expected results from hex files
//     2. loads the weights ONCE (bottom row first)
//     3. runs NV compute passes with the weights still in place, applying the
//        skew itself (row r gets its activation at compute cycle r)
//     4. compares the full result word of every pass with the golden value
//     It also checks busy / result_valid, that a stray start_load during a
//     compute pass is ignored, and that results stay put while idle.
//
// tb_array : clock plus checkers for N = 3, 4 and 8, then a summary.
//
// VEC_DIR is where the hex files are, relative to the simulator's working
// directory. The default is right for Vivado's xsim run folder of the
// project at <repo>/vivado/pe_sim/. For another simulator, run it from the
// repo root and use "sim/vectors/".
// =====================================================================

module array_checker #(
    parameter N       = 4,
    parameter DW      = 8,
    parameter NV      = 200,
    parameter NSETS   = 2,
    parameter VEC_DIR = "../../../../../../sim/vectors/"
)(
    input  wire        clk,
    output reg         done,
    output reg  [31:0] errors,
    output reg  [31:0] checks
);

    localparam AW = 2*DW + $clog2(N);

    reg rst_n, start_load, start_compute;
    reg  [N*DW-1:0] weight_col_in, act_row_in;
    wire [N*AW-1:0] result_flat;
    wire            result_valid, busy;

    systolic_array #(.N(N), .DATA_WIDTH(DW)) dut (
        .clk(clk), .rst_n(rst_n),
        .start_load(start_load), .start_compute(start_compute),
        .weight_col_in(weight_col_in), .act_row_in(act_row_in),
        .result_flat(result_flat), .result_valid(result_valid), .busy(busy)
    );

    reg [N*DW-1:0]  wmem [0:N-1];
    reg [N*DW-1:0]  amem [0:NV-1];
    reg [N*AW-1:0]  emem [0:NV-1];
    reg [8*256-1:0] fname;
    integer s, k, v, t, c;
    reg set_ok;

    task fail;
        input [8*48-1:0] msg;
        begin
            errors = errors + 1;
            if (errors <= 5) $display("ERROR (N=%0d, set %0d, vector %0d): %0s", N, s, v, msg);
        end
    endtask

    initial begin
        errors = 0;  checks = 0;  done = 0;
        s = 0;  v = 0;
        rst_n = 0;  start_load = 0;  start_compute = 0;
        weight_col_in = 0;  act_row_in = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        @(negedge clk);

        if (busy)         fail("busy after reset");
        if (result_valid) fail("result_valid after reset");

        for (s = 0; s < NSETS; s = s + 1) begin
            // ---- read the golden vectors ----
            $sformat(fname, "%0sN%0d_s%0d_weights.hex", VEC_DIR, N, s);
            $readmemh(fname, wmem);
            $sformat(fname, "%0sN%0d_s%0d_acts.hex", VEC_DIR, N, s);
            $readmemh(fname, amem);
            $sformat(fname, "%0sN%0d_s%0d_expected.hex", VEC_DIR, N, s);
            $readmemh(fname, emem);

            set_ok = !(^wmem[0] === 1'bx) && !(^amem[0] === 1'bx) && !(^emem[NV-1] === 1'bx);
            if (!set_ok) begin
                $display("ERROR (N=%0d, set %0d): could not read vector files from %0s", N, s, VEC_DIR);
                errors = errors + 1;
            end else begin
                // ---- load the weights once, bottom row of W first ----
                start_load = 1;  @(negedge clk);  start_load = 0;
                for (k = 0; k < N; k = k + 1) begin
                    if (!busy) fail("busy low while loading");
                    weight_col_in = wmem[N-1-k];
                    @(negedge clk);
                end
                if (busy) fail("busy high after load");

                // ---- NV compute passes, weights are NOT reloaded ----
                for (v = 0; v < NV; v = v + 1) begin
                    start_compute = 1;  @(negedge clk);  start_compute = 0;
                    for (t = 0; t < 2*N; t = t + 1) begin
                        if (!busy)        fail("busy low while computing");
                        if (result_valid) fail("result_valid high while computing");
                        // skew: row t gets its activation at compute cycle t, zeros otherwise
                        act_row_in = {N*DW{1'b0}};
                        if (t < N) act_row_in[t*DW +: DW] = amem[v][t*DW +: DW];
                        // stray start_load in the middle of a pass must be ignored
                        start_load = ((v % 50) == 7) && (t == 1);
                        @(negedge clk);
                    end
                    start_load = 0;

                    if (busy)          fail("busy high after compute");
                    if (!result_valid) fail("result_valid low after compute");
                    checks = checks + 1;
                    if (result_flat !== emem[v]) begin
                        fail("result mismatch");
                        if (errors <= 5)
                            for (c = 0; c < N; c = c + 1)
                                if (result_flat[c*AW +: AW] !== emem[v][c*AW +: AW])
                                    $display("    column %0d: got %0d, expected %0d", c,
                                             $signed(result_flat[c*AW +: AW]),
                                             $signed(emem[v][c*AW +: AW]));
                    end

                    // result must stay put and valid while idle
                    @(negedge clk);
                    if (!result_valid)           fail("result_valid dropped while idle");
                    if (result_flat !== emem[v]) fail("result changed while idle");
                end
            end
        end
        done = 1;
    end

endmodule


module tb_array;

    reg clk;
    initial clk = 0;
    always #5 clk = ~clk;

    wire        d3, d4, d8;
    wire [31:0] e3, e4, e8, c3, c4, c8;

    array_checker #(.N(3)) chk3 (.clk(clk), .done(d3), .errors(e3), .checks(c3));
    array_checker #(.N(4)) chk4 (.clk(clk), .done(d4), .errors(e4), .checks(c4));
    array_checker #(.N(8)) chk8 (.clk(clk), .done(d8), .errors(e8), .checks(c8));

    integer total;

    initial begin
        wait (d3 && d4 && d8);
        @(negedge clk);
        total = e3 + e4 + e8;
        $display("------------------------------------------------------");
        $display("N=3: %0d result checks, %0d errors", c3, e3);
        $display("N=4: %0d result checks, %0d errors", c4, e4);
        $display("N=8: %0d result checks, %0d errors", c8, e8);
        if (total == 0) $display("ALL TESTS PASSED");
        else            $display("TESTS FAILED: %0d errors", total);
        $display("------------------------------------------------------");
        $finish;
    end

endmodule
