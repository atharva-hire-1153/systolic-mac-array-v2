`timescale 1ns/1ps

// =====================================================================
// Testbench for systolic_axil (AXI-Lite wrapper around engine A), N = 4 and 8.
//
// A small bus-master model (tasks axil_write / axil_read) plays the role of software:
//   write the weight words, START_LOAD, poll STATUS, write the activation words,
//   START_COMPUTE, poll STATUS, read the result words.
// Results are compared with the NumPy golden vectors (sign-extended to 32 bits).
//
// Also checked: register map (CONTROL reads 0, unmapped reads 0), byte strobes, weight
// read-back, BUSY visible on the very first poll after a START, RESULT_VALID never
// high together with BUSY, writes during BUSY ignored (N = 8), delayed BREADY/RREADY,
// and read data held stable until RREADY.
//
// SYSTEM line: bus clock cycles per vector, including all writes, polls and reads
// (to compare with the core's 2N+1 cycles).
// =====================================================================

module axil_checker #(
    parameter N       = 8,
    parameter NV      = 60,
    parameter NSETS   = 2,
    parameter VEC_DIR = "../../../../../../sim/vectors/"
)(
    input  wire        clk,
    output reg         done,
    output reg  [31:0] errors,
    output reg  [31:0] checks,
    output reg  [31:0] sys_cycles,
    output reg  [31:0] sys_vectors
);

    localparam FILEV = 200;                 // vectors per hex file; this test uses the first NV
    localparam DW  = 8;
    localparam AW  = 2*DW + $clog2(N);
    localparam WW  = N*N*DW/32;
    localparam AWN = N*DW/32;
    // register map from the spec (written out here, independent of the RTL formulas)
    localparam [7:0] ACT_BASE = (N == 8) ? 8'h50 : 8'h20;
    localparam [7:0] RES_BASE = (N == 8) ? 8'h60 : 8'h40;

    reg         rstn;
    reg  [7:0]  awaddr, araddr;
    reg         awvalid, wvalid, bready, arvalid, rready;
    reg  [31:0] wdata;
    reg  [3:0]  wstrb;
    wire        awready, wready, bvalid, arready, rvalid;
    wire [1:0]  bresp, rresp;
    wire [31:0] rdata;

    systolic_axil #(.N(N), .ADDR_W(8)) dut (
        .s_axi_aclk(clk), .s_axi_aresetn(rstn),
        .s_axi_awaddr(awaddr), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
        .s_axi_wdata(wdata), .s_axi_wstrb(wstrb), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
        .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
        .s_axi_araddr(araddr), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
        .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready)
    );

    reg [N*DW-1:0]    wmem [0:N-1];
    reg [N*DW-1:0]    amem [0:FILEV-1];
    reg [N*AW-1:0]    emem [0:FILEV-1];
    reg [N*N*DW-1:0]  mat;
    reg [8*256-1:0]   fname;
    integer s, v, c, i, j, g, seed, cyc, v_start;
    reg [31:0] rd, st, exp32;
    reg set_ok;

    always @(posedge clk) cyc = cyc + 1;

    task fail;
        input [8*48-1:0] msg;
        begin
            errors = errors + 1;
            if (errors <= 5) $display("ERROR (N=%0d, set %0d, vector %0d): %0s", N, s, v, msg);
        end
    endtask

    // ---- bus master model ----
    task axil_write;
        input [7:0]  addr;
        input [31:0] data;
        input [3:0]  strb;
        reg aw_ok, w_ok;
        integer d, gg;
        begin
            @(negedge clk);
            awaddr = addr;  awvalid = 1;
            wdata  = data;  wstrb = strb;  wvalid = 1;
            bready = 0;
            aw_ok = 0;  w_ok = 0;
            while (!(aw_ok && w_ok)) begin
                @(posedge clk);
                if (awvalid && awready) aw_ok = 1;
                if (wvalid  && wready ) w_ok  = 1;
                @(negedge clk);
                if (aw_ok) awvalid = 0;
                if (w_ok)  wvalid  = 0;
            end
            gg = 0;
            while (!bvalid && gg < 100) begin @(negedge clk); gg = gg + 1; end
            if (!bvalid) fail("no write response");
            if (bresp !== 2'b00) fail("bad write response");
            d = $random(seed) & 3;
            repeat (d) begin @(negedge clk); if (!bvalid) fail("bvalid dropped before bready"); end
            bready = 1;  @(negedge clk);  bready = 0;
        end
    endtask

    task axil_read;
        input  [7:0]  addr;
        output [31:0] data;
        reg ar_ok;
        reg [31:0] first;
        integer d, gg;
        begin
            @(negedge clk);
            araddr = addr;  arvalid = 1;  rready = 0;
            ar_ok = 0;
            while (!ar_ok) begin
                @(posedge clk);
                if (arvalid && arready) ar_ok = 1;
                @(negedge clk);
                if (ar_ok) arvalid = 0;
            end
            gg = 0;
            while (!rvalid && gg < 100) begin @(negedge clk); gg = gg + 1; end
            if (!rvalid) fail("no read data");
            if (rresp !== 2'b00) fail("bad read response");
            data = rdata;  first = rdata;
            d = $random(seed) & 3;
            repeat (d) begin @(negedge clk); if (!rvalid || rdata !== first) fail("read data not held"); end
            rready = 1;  @(negedge clk);  rready = 0;
        end
    endtask

    // A CONTROL write followed by a STATUS read that is issued in the very cycle the write
    // response appears (reads and writes are independent channels in AXI, so a master may do this).
    // This is the cycle in which the one-cycle start pulse is high, before the engine shows BUSY.
    task axil_write_status;
        input  [7:0]  addr;
        input  [31:0] data;
        input  [3:0]  strb;
        output [31:0] status;
        reg aw_ok, w_ok, ar_ok;
        integer gg;
        begin
            @(negedge clk);
            awaddr = addr;  awvalid = 1;
            wdata  = data;  wstrb = strb;  wvalid = 1;
            bready = 0;
            aw_ok = 0;  w_ok = 0;
            while (!(aw_ok && w_ok)) begin
                @(posedge clk);
                if (awvalid && awready) aw_ok = 1;
                if (wvalid  && wready ) w_ok  = 1;
                @(negedge clk);
                if (aw_ok) awvalid = 0;
                if (w_ok)  wvalid  = 0;
            end
            gg = 0;
            while (!bvalid && gg < 100) begin @(negedge clk); gg = gg + 1; end
            if (!bvalid) fail("no write response");
            if (bresp !== 2'b00) fail("bad write response");
            // the response is visible now: take it, and issue the STATUS read in the same cycle
            bready = 1;  araddr = 8'h04;  arvalid = 1;  rready = 0;  ar_ok = 0;
            while (!ar_ok) begin
                @(posedge clk);
                if (arvalid && arready) ar_ok = 1;
                @(negedge clk);
                bready = 0;
                if (ar_ok) arvalid = 0;
            end
            gg = 0;
            while (!rvalid && gg < 100) begin @(negedge clk); gg = gg + 1; end
            if (!rvalid) fail("no read data");
            status = rdata;
            rready = 1;  @(negedge clk);  rready = 0;
        end
    endtask

    initial begin
        errors = 0;  checks = 0;  done = 0;  sys_cycles = 0;  sys_vectors = 0;
        cyc = 0;  seed = 5 + N;  s = 0;  v = 0;
        rstn = 0;  awvalid = 0;  wvalid = 0;  bready = 0;  arvalid = 0;  rready = 0;
        awaddr = 0;  araddr = 0;  wdata = 0;  wstrb = 0;
        repeat (4) @(negedge clk);
        rstn = 1;
        repeat (2) @(negedge clk);

        // ---- register map and byte strobes ----
        axil_read(8'h00, rd);   if (rd !== 32'd0) fail("CONTROL does not read 0");
        axil_read(8'h08, rd);   if (rd !== 32'd0) fail("unmapped address does not read 0");
        axil_read(8'h04, rd);   if (rd !== 32'd0) fail("STATUS not 0 after reset");
        axil_write(ACT_BASE, 32'hAABBCCDD, 4'hF);
        axil_write(ACT_BASE, 32'h11223344, 4'b0101);
        axil_read(ACT_BASE, rd);
        if (rd !== 32'hAA22CC44) fail("byte strobes wrong");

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
                for (i = 0; i < N; i = i + 1) mat[i*N*DW +: N*DW] = wmem[i];

                // ---- weights: write, read back, load ----
                for (i = 0; i < WW; i = i + 1)
                    axil_write(8'h10 + 4*i, mat[32*i +: 32], 4'hF);
                for (i = 0; i < WW; i = i + 1) begin
                    axil_read(8'h10 + 4*i, rd);
                    if (rd !== mat[32*i +: 32]) fail("weight read-back wrong");
                end
                axil_write_status(8'h00, 32'h1, 4'hF, st);
                if (!st[0]) fail("BUSY not visible right after START_LOAD");
                g = 0;
                while (st[0] && g < 200) begin axil_read(8'h04, st); g = g + 1; end
                if (st[0]) fail("load never finished");

                // ---- vectors ----
                for (v = 0; v < NV; v = v + 1) begin
                    v_start = cyc;
                    for (j = 0; j < AWN; j = j + 1)
                        axil_write(ACT_BASE + 4*j, amem[v][32*j +: 32], 4'hF);
                    axil_write_status(8'h00, 32'h2, 4'hF, st);
                    if (!st[0]) fail("BUSY not visible right after START_COMPUTE");
                    if (st[0] && st[1]) fail("RESULT_VALID high while BUSY");
                    if (N == 8 && (v % 25) == 3)
                        axil_write(ACT_BASE, 32'hDEADBEEF, 4'hF);     // must be ignored (busy)
                    g = 0;
                    while (!st[1] && g < 200) begin axil_read(8'h04, st); g = g + 1; end
                    if (!st[1]) fail("result never valid");
                    for (c = 0; c < N; c = c + 1) begin
                        axil_read(RES_BASE + 4*c, rd);
                        exp32 = {{(32-AW){emem[v][c*AW + AW - 1]}}, emem[v][c*AW +: AW]};
                        if (rd !== exp32) begin
                            fail("result word mismatch");
                            if (errors <= 5) $display("    column %0d: got %0d, expected %0d", c, $signed(rd), $signed(exp32));
                        end
                    end
                    checks = checks + 1;
                    sys_cycles  = sys_cycles + (cyc - v_start);
                    sys_vectors = sys_vectors + 1;
                    if (N == 8 && (v % 25) == 3) begin
                        axil_read(ACT_BASE, rd);
                        if (rd !== amem[v][31:0]) fail("write during BUSY was not ignored");
                    end
                end
            end
        end
        done = 1;
    end

endmodule


module tb_axil;

    reg clk;
    initial clk = 0;
    always #5 clk = ~clk;

    wire        d4, d8;
    wire [31:0] e4, e8, c4, c8, y4, y8, n4, n8;

    axil_checker #(.N(4)) chk4 (.clk(clk), .done(d4), .errors(e4), .checks(c4), .sys_cycles(y4), .sys_vectors(n4));
    axil_checker #(.N(8)) chk8 (.clk(clk), .done(d8), .errors(e8), .checks(c8), .sys_cycles(y8), .sys_vectors(n8));

    integer total;

    initial begin
        wait (d4 && d8);
        @(negedge clk);
        total = e4 + e8;
        $display("------------------------------------------------------");
        $display("N=4: %0d vectors through the bus, %0d errors", c4, e4);
        $display("N=8: %0d vectors through the bus, %0d errors", c8, e8);
        $display("SYSTEM N=4: %0d vectors in %0d cycles", n4, y4);
        $display("SYSTEM N=8: %0d vectors in %0d cycles", n8, y8);
        if (total == 0) $display("ALL TESTS PASSED");
        else            $display("TESTS FAILED: %0d errors", total);
        $display("------------------------------------------------------");
        $finish;
    end

endmodule
