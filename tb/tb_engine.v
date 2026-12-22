`timescale 1ns/1ps

// =====================================================================
// Testbench for systolic_engine (Engine A) against the NumPy golden vectors.
//
// Here the testbench behaves like a real sender: it puts the WHOLE weight matrix
// and the WHOLE activation vector on flat buses, pulses start_load / start_compute,
// holds the data until the engine is idle again, and reads the flat result.
// There is no row sequencing and no skew in this file; the engine does all of it.
//
// It also measures, in clock cycles:
//   LATENCY    : from the start_compute pulse to the first cycle with result_valid = 1
//   THROUGHPUT : cycles per vector when passes are issued back to back
// and checks that busy / result_valid behave.
//
// VEC_DIR works exactly as in tb_array.v (relative to the simulator's working folder).
// =====================================================================

module engine_checker #(
    parameter N       = 4,
    parameter DW      = 8,
    parameter NV      = 200,
    parameter NSETS   = 2,
    parameter VEC_DIR = "../../../../../../sim/vectors/"
)(
    input  wire        clk,
    output reg         done,
    output reg  [31:0] errors,
    output reg  [31:0] checks,
    output reg  [31:0] latency_cycles,
    output reg  [31:0] total_cycles,
    output reg  [31:0] total_vectors
);

    localparam AW = 2*DW + $clog2(N);

    reg rst_n, start_load, start_compute;
    reg  [N*N*DW-1:0] weight_matrix;
    reg  [N*DW-1:0]   act_vector;
    wire [N*AW-1:0]   result;
    wire              result_valid, busy;

    systolic_engine #(.N(N), .DATA_WIDTH(DW)) dut (
        .clk(clk), .rst_n(rst_n),
        .start_load(start_load), .weight_matrix(weight_matrix),
        .start_compute(start_compute), .act_vector(act_vector),
        .result(result), .result_valid(result_valid), .busy(busy)
    );

    reg [N*DW-1:0]  wmem [0:N-1];
    reg [N*DW-1:0]  amem [0:NV-1];
    reg [N*AW-1:0]  emem [0:NV-1];
    reg [8*256-1:0] fname;
    integer s, r, v, c, lat, guard;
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
        latency_cycles = 0;  total_cycles = 0;  total_vectors = 0;
        s = 0;  v = 0;
        rst_n = 0;  start_load = 0;  start_compute = 0;
        weight_matrix = 0;  act_vector = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        @(negedge clk);
        if (busy)         fail("busy after reset");
        if (result_valid) fail("result_valid after reset");

        for (s = 0; s < NSETS; s = s + 1) begin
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
                // ---- send the whole matrix, pulse, hold until the engine is idle ----
                for (r = 0; r < N; r = r + 1)
                    weight_matrix[r*N*DW +: N*DW] = wmem[r];
                start_load = 1;  @(negedge clk);  start_load = 0;
                if (!busy) fail("busy did not rise after start_load");
                guard = 0;
                while (busy && guard < 1000) begin @(negedge clk); guard = guard + 1; end
                if (busy) fail("load never finished");

                // ---- NV passes back to back, one vector each ----
                for (v = 0; v < NV; v = v + 1) begin
                    act_vector = amem[v];
                    lat = 0;
                    start_compute = 1;  @(negedge clk);  start_compute = 0;
                    if (!busy) fail("busy did not rise after start_compute");
                    // stray start_load in the middle of a pass must be ignored
                    if ((v % 50) == 7) begin start_load = 1; @(negedge clk); start_load = 0; lat = lat + 1; end
                    lat = lat + 1;
                    guard = 0;
                    while (!result_valid && guard < 1000) begin
                        if (!busy) fail("busy low while computing");
                        @(negedge clk);  lat = lat + 1;  guard = guard + 1;
                    end
                    if (!result_valid) fail("result_valid never rose");
                    if (v == 0 && s == 0) latency_cycles = lat;
                    total_cycles  = total_cycles + lat;
                    total_vectors = total_vectors + 1;
                    if (busy) fail("busy high when result_valid rose");

                    checks = checks + 1;
                    if (result !== emem[v]) begin
                        fail("result mismatch");
                        if (errors <= 5)
                            for (c = 0; c < N; c = c + 1)
                                if (result[c*AW +: AW] !== emem[v][c*AW +: AW])
                                    $display("    column %0d: got %0d, expected %0d", c,
                                             $signed(result[c*AW +: AW]), $signed(emem[v][c*AW +: AW]));
                    end
                end
            end
        end
        done = 1;
    end

endmodule


module tb_engine;

    reg clk;
    initial clk = 0;
    always #5 clk = ~clk;

    wire        d3, d4, d8;
    wire [31:0] e3, e4, e8, c3, c4, c8, l3, l4, l8, t3, t4, t8, n3, n4, n8;

    engine_checker #(.N(3)) chk3 (.clk(clk), .done(d3), .errors(e3), .checks(c3), .latency_cycles(l3), .total_cycles(t3), .total_vectors(n3));
    engine_checker #(.N(4)) chk4 (.clk(clk), .done(d4), .errors(e4), .checks(c4), .latency_cycles(l4), .total_cycles(t4), .total_vectors(n4));
    engine_checker #(.N(8)) chk8 (.clk(clk), .done(d8), .errors(e8), .checks(c8), .latency_cycles(l8), .total_cycles(t8), .total_vectors(n8));

    integer total;

    initial begin
        wait (d3 && d4 && d8);
        @(negedge clk);
        total = e3 + e4 + e8;
        $display("------------------------------------------------------");
        $display("N=3: %0d result checks, %0d errors", c3, e3);
        $display("N=4: %0d result checks, %0d errors", c4, e4);
        $display("N=8: %0d result checks, %0d errors", c8, e8);
        $display("LATENCY N=3: %0d cycles", l3);
        $display("LATENCY N=4: %0d cycles", l4);
        $display("LATENCY N=8: %0d cycles", l8);
        $display("THROUGHPUT N=3: %0d vectors in %0d cycles", n3, t3);
        $display("THROUGHPUT N=4: %0d vectors in %0d cycles", n4, t4);
        $display("THROUGHPUT N=8: %0d vectors in %0d cycles", n8, t8);
        if (total == 0) $display("ALL TESTS PASSED");
        else            $display("TESTS FAILED: %0d errors", total);
        $display("------------------------------------------------------");
        $finish;
    end

endmodule
