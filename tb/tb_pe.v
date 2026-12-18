`timescale 1ns/1ps

// =====================================================================
// Self-checking testbench for the v2 PE.
//
//  1. pe_checker : drives one PE with random stimulus (with extra weight on
//     corner values) and compares it EVERY cycle against a behavioral
//     reference model. Instantiated several times with different widths.
//  2. tb_pe      : also runs a short directed test with hand-computed
//     numbers, which does not depend on the reference model.
//
// Timing convention: inputs change only on the falling clock edge, and
// outputs are checked on the falling edge, so nothing races with the
// rising edge where the PE and the model both update.
// =====================================================================

module pe_checker #(
    parameter DATA_WIDTH = 8,       // must be <= 24
    parameter ACC_WIDTH  = 19,      // must be <= 32
    parameter SEED       = 1,
    parameter NCYCLES    = 20000
)(
    input  wire        clk,
    output reg         done,
    output reg  [31:0] errors,
    output reg  [31:0] checks
);

    // ---- signals driving the DUT ----
    reg rst_n, weight_en, compute_en;
    reg signed [DATA_WIDTH-1:0] weight_in, act_in;
    reg signed [ACC_WIDTH-1:0]  psum_in;

    wire signed [DATA_WIDTH-1:0] act_out, weight_out;
    wire signed [ACC_WIDTH-1:0]  psum_out;

    pe #(.DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)) dut (
        .clk(clk), .rst_n(rst_n),
        .weight_en(weight_en), .compute_en(compute_en),
        .weight_in(weight_in), .act_in(act_in), .psum_in(psum_in),
        .act_out(act_out), .psum_out(psum_out), .weight_out(weight_out)
    );

    // ---- reference model ----
    // The arithmetic is done in 64 bits and only then cut down to ACC_WIDTH,
    // so it does not share the DUT's width handling.
    reg signed [DATA_WIDTH-1:0] m_weight, m_act;
    reg signed [ACC_WIDTH-1:0]  m_psum;
    reg signed [63:0]           full;

    always @(posedge clk) begin
        if (!rst_n) begin
            m_weight <= 0;
            m_act    <= 0;
            m_psum   <= 0;
        end else if (weight_en) begin
            m_weight <= weight_in;
        end else if (compute_en) begin
            full   = psum_in + act_in * m_weight;   // 64-bit signed math
            m_act  <= act_in;
            m_psum <= full;                          // keeps the low ACC_WIDTH bits
        end
    end

    // ---- random value generators, biased toward corner values ----
    function [DATA_WIDTH-1:0] pick_data;
        input [31:0] r;
        begin
            case (r[2:0])
                3'd0:    pick_data = {1'b1, {(DATA_WIDTH-1){1'b0}}};  // most negative
                3'd1:    pick_data = {1'b0, {(DATA_WIDTH-1){1'b1}}};  // most positive
                3'd2:    pick_data = {DATA_WIDTH{1'b1}};              // -1
                3'd3:    pick_data = {DATA_WIDTH{1'b0}};              // 0
                default: pick_data = r[31:8];                         // random
            endcase
        end
    endfunction

    function [ACC_WIDTH-1:0] pick_acc;
        input [31:0] r;
        begin
            case (r[2:0])
                3'd0:    pick_acc = {1'b1, {(ACC_WIDTH-1){1'b0}}};
                3'd1:    pick_acc = {1'b0, {(ACC_WIDTH-1){1'b1}}};
                3'd2:    pick_acc = {ACC_WIDTH{1'b1}};
                3'd3:    pick_acc = {ACC_WIDTH{1'b0}};
                default: pick_acc = r;
            endcase
        end
    endfunction

    // ---- stimulus and checking ----
    integer seed;
    integer cycle;
    reg [31:0] r1, r2, r3, r4;

    initial begin
        seed = SEED;  cycle = 0;
        done = 0;  errors = 0;  checks = 0;
        rst_n = 0;  weight_en = 0;  compute_en = 0;
        weight_in = 0;  act_in = 0;  psum_in = 0;
    end

    always @(negedge clk) begin
        if (!done) begin
            // 1. compare the outputs produced by the last rising edge
            if (cycle >= 2) begin
                checks = checks + 1;
                if (act_out !== m_act || psum_out !== m_psum || weight_out !== m_weight) begin
                    errors = errors + 1;
                    if (errors <= 5)
                        $display("MISMATCH (DW=%0d ACC=%0d) cycle %0d: got act=%0d psum=%0d w=%0d, expected act=%0d psum=%0d w=%0d",
                                 DATA_WIDTH, ACC_WIDTH, cycle,
                                 act_out, psum_out, weight_out, m_act, m_psum, m_weight);
                end
            end

            // 2. choose the inputs for the next rising edge
            r1 = $random(seed);
            r2 = $random(seed);
            r3 = $random(seed);
            r4 = $random(seed);

            rst_n      = (cycle < 3) ? 1'b0 : (r1[5:0] != 6'd0);  // reset about 1 cycle in 64
            weight_en  = (r1[7:6] == 2'd0);                        // about 25 percent
            compute_en = r1[8];                                    // about 50 percent (both can be 1)
            weight_in  = pick_data(r2);
            act_in     = pick_data(r3);
            psum_in    = pick_acc(r4);

            cycle = cycle + 1;
            if (cycle == NCYCLES) done = 1;
        end
    end

endmodule


module tb_pe;

    // ---- clock: 10 ns period ----
    reg clk;
    initial clk = 0;
    always #5 clk = ~clk;

    // ---- four random checkers with different widths ----
    wire        done0, done1, done2, done3;
    wire [31:0] err0, err1, err2, err3;
    wire [31:0] chk0, chk1, chk2, chk3;

    pe_checker #(.DATA_WIDTH(8),  .ACC_WIDTH(19), .SEED(11)) chk_8_19  (.clk(clk), .done(done0), .errors(err0), .checks(chk0));
    pe_checker #(.DATA_WIDTH(8),  .ACC_WIDTH(32), .SEED(22)) chk_8_32  (.clk(clk), .done(done1), .errors(err1), .checks(chk1));
    pe_checker #(.DATA_WIDTH(4),  .ACC_WIDTH(12), .SEED(33)) chk_4_12  (.clk(clk), .done(done2), .errors(err2), .checks(chk2));
    pe_checker #(.DATA_WIDTH(12), .ACC_WIDTH(28), .SEED(44)) chk_12_28 (.clk(clk), .done(done3), .errors(err3), .checks(chk3));

    // ---- directed test: one default PE (DATA_WIDTH=8, ACC_WIDTH=19) ----
    reg d_rst_n, d_weight_en, d_compute_en;
    reg signed [7:0]  d_weight_in, d_act_in;
    reg signed [18:0] d_psum_in;
    wire signed [7:0]  d_act_out, d_weight_out;
    wire signed [18:0] d_psum_out;
    integer d_errors, d_checks;

    pe dpe (
        .clk(clk), .rst_n(d_rst_n),
        .weight_en(d_weight_en), .compute_en(d_compute_en),
        .weight_in(d_weight_in), .act_in(d_act_in), .psum_in(d_psum_in),
        .act_out(d_act_out), .psum_out(d_psum_out), .weight_out(d_weight_out)
    );

    // Apply inputs now (we are at a falling edge), then wait one full cycle.
    task step;
        input rst;  input wen;  input cen;
        input signed [7:0]  w;
        input signed [7:0]  a;
        input signed [18:0] p;
        begin
            d_rst_n = rst;  d_weight_en = wen;  d_compute_en = cen;
            d_weight_in = w;  d_act_in = a;  d_psum_in = p;
            @(negedge clk);
        end
    endtask

    task expect_out;
        input signed [7:0]  e_act;
        input signed [18:0] e_psum;
        input signed [7:0]  e_w;
        begin
            d_checks = d_checks + 1;
            if (d_act_out !== e_act || d_psum_out !== e_psum || d_weight_out !== e_w) begin
                d_errors = d_errors + 1;
                $display("DIRECTED MISMATCH #%0d: got act=%0d psum=%0d w=%0d, expected act=%0d psum=%0d w=%0d",
                         d_checks, d_act_out, d_psum_out, d_weight_out, e_act, e_psum, e_w);
            end
        end
    endtask

    integer total_errors;

    initial begin
        d_errors = 0;  d_checks = 0;
        d_rst_n = 0;  d_weight_en = 0;  d_compute_en = 0;
        d_weight_in = 0;  d_act_in = 0;  d_psum_in = 0;
        @(negedge clk);                                   // align to a falling edge

        //   rst wen cen    w     a      psum      -> expected (act, psum, weight)
        step(0, 0, 0,    0,    0,      0);  expect_out(   0,      0,    0);  // reset clears everything
        step(1, 1, 0,    3,    0,      0);  expect_out(   0,      0,    3);  // load weight 3
        step(1, 0, 1,    0,    5,     10);  expect_out(   5,     25,    3);  // 10 + 5*3 = 25
        step(1, 1, 0,   -4,    0,      0);  expect_out(   5,     25,   -4);  // new weight -4, outputs hold
        step(1, 0, 1,    0,    7,     -3);  expect_out(   7,    -31,   -4);  // -3 + 7*(-4) = -31
        step(1, 0, 0,   99,  100,   1000);  expect_out(   7,    -31,   -4);  // neither enable: all hold
        step(1, 1, 1,    2,    9,     50);  expect_out(   7,    -31,    2);  // both: weight load wins
        step(1, 1, 0, -128,    0,      0);  expect_out(   7,    -31, -128);  // most negative weight
        step(1, 0, 1,    0, -128,      0);  expect_out(-128,  16384, -128);  // (-128)*(-128) = +16384
        step(0, 1, 1,    5,    5,      5);  expect_out(   0,      0,    0);  // reset beats both enables

        // ---- wait for the random checkers, then report ----
        wait (done0 && done1 && done2 && done3);
        @(negedge clk);

        total_errors = d_errors + err0 + err1 + err2 + err3;
        $display("------------------------------------------------------");
        $display("Directed        : %0d checks, %0d errors", d_checks, d_errors);
        $display("Random DW=8  ACC=19: %0d checks, %0d errors", chk0, err0);
        $display("Random DW=8  ACC=32: %0d checks, %0d errors", chk1, err1);
        $display("Random DW=4  ACC=12: %0d checks, %0d errors", chk2, err2);
        $display("Random DW=12 ACC=28: %0d checks, %0d errors", chk3, err3);
        if (total_errors == 0) $display("ALL TESTS PASSED");
        else                   $display("TESTS FAILED: %0d errors", total_errors);
        $display("------------------------------------------------------");
        $finish;
    end

endmodule
