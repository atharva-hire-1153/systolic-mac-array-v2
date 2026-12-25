// AXI-Lite slave wrapper around systolic_engine (engine A).
// Plain Verilog-2001. 32-bit data, byte addresses, word-aligned accesses.
// N must be a multiple of 4 (weights and activations then pack into whole 32-bit words).
//
// Register map (N = 8 shown; WEIGHT words = N*N/4, ACT words = N/4, RESULT words = N):
//   0x00 CONTROL    write: bit0 = START_LOAD, bit1 = START_COMPUTE (a 1 makes a one-cycle pulse)
//   0x04 STATUS     read : bit0 = BUSY, bit1 = RESULT_VALID (never 1 while BUSY is 1)
//   0x10 WEIGHT0..  read/write: weight matrix, row-major, four 8-bit weights per word
//   0x50 ACT0..     read/write: activation vector, four 8-bit values per word
//   0x60 RESULT0..  read: result of column c, sign-extended to 32 bits
//   (ACT base = 0x10 + 4*weight words; RESULT base = next multiple of 0x20 after the ACT words)
//
// Behaviour: WEIGHT/ACT/CONTROL writes are ignored while BUSY (so the engine inputs cannot change
// mid-pass). BUSY already covers the cycle between a CONTROL write and the engine starting, so
// software can poll STATUS immediately. One outstanding transaction at a time; responses are
// always OKAY. Unmapped reads return 0; unmapped writes are ignored. WEIGHT/ACT registers have no
// reset (their value is undefined until written). See docs/axi-lite-wrapper-spec.md.
module systolic_axil #(
    parameter N      = 8,
    parameter ADDR_W = 8
)(
    input  wire                 s_axi_aclk,
    input  wire                 s_axi_aresetn,   // synchronous, active low

    input  wire [ADDR_W-1:0]    s_axi_awaddr,
    input  wire                 s_axi_awvalid,
    output wire                 s_axi_awready,

    input  wire [31:0]          s_axi_wdata,
    input  wire [3:0]           s_axi_wstrb,
    input  wire                 s_axi_wvalid,
    output wire                 s_axi_wready,

    output wire [1:0]           s_axi_bresp,
    output reg                  s_axi_bvalid,
    input  wire                 s_axi_bready,

    input  wire [ADDR_W-1:0]    s_axi_araddr,
    input  wire                 s_axi_arvalid,
    output wire                 s_axi_arready,

    output reg  [31:0]          s_axi_rdata,
    output wire [1:0]           s_axi_rresp,
    output reg                  s_axi_rvalid,
    input  wire                 s_axi_rready
);

    localparam DW          = 8;
    localparam ACC         = 2*DW + $clog2(N);
    localparam WW          = N*N*DW/32;                       // weight words
    localparam AWN         = N*DW/32;                         // activation words
    localparam WEIGHT_WORD = 4;                               // byte 0x10
    localparam ACT_WORD    = WEIGHT_WORD + WW;
    localparam RES_WORD    = ((ACT_WORD + AWN + 7) / 8) * 8;  // next multiple of 0x20 bytes

    // ---------------- storage ----------------
    reg [N*N*DW-1:0] weight_regs;
    reg [N*DW-1:0]   act_regs;
    reg              start_load_q, start_compute_q;

    wire             engine_busy, result_valid;
    wire [N*ACC-1:0] result;
    wire             busy_ext = engine_busy | start_load_q | start_compute_q;

    systolic_engine #(.N(N), .DATA_WIDTH(DW), .ACC_WIDTH(ACC)) u_engine (
        .clk           (s_axi_aclk),
        .rst_n         (s_axi_aresetn),
        .start_load    (start_load_q),
        .weight_matrix (weight_regs),
        .start_compute (start_compute_q),
        .act_vector    (act_regs),
        .result        (result),
        .result_valid  (result_valid),
        .busy          (engine_busy)
    );

    // ---------------- write channel ----------------
    reg                 aw_pend, w_pend;
    reg [ADDR_W-1:2]    waddr_q;
    reg [31:0]          wdata_q;
    reg [3:0]           wstrb_q;

    assign s_axi_awready = ~aw_pend & ~s_axi_bvalid;
    assign s_axi_wready  = ~w_pend  & ~s_axi_bvalid;
    assign s_axi_bresp   = 2'b00;
    assign s_axi_rresp   = 2'b00;

    wire do_write = aw_pend & w_pend & ~s_axi_bvalid;

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            aw_pend         <= 1'b0;
            w_pend          <= 1'b0;
            s_axi_bvalid    <= 1'b0;
            start_load_q    <= 1'b0;
            start_compute_q <= 1'b0;
        end else begin
            start_load_q    <= 1'b0;                 // pulses last one cycle
            start_compute_q <= 1'b0;

            if (s_axi_awvalid && s_axi_awready) begin
                aw_pend <= 1'b1;
                waddr_q <= s_axi_awaddr[ADDR_W-1:2];
            end
            if (s_axi_wvalid && s_axi_wready) begin
                w_pend  <= 1'b1;
                wdata_q <= s_axi_wdata;
                wstrb_q <= s_axi_wstrb;
            end

            if (do_write) begin
                aw_pend      <= 1'b0;
                w_pend       <= 1'b0;
                s_axi_bvalid <= 1'b1;
                if (waddr_q == 0 && !busy_ext && wstrb_q[0]) begin
                    start_load_q    <= wdata_q[0];
                    start_compute_q <= wdata_q[1];
                end
            end

            if (s_axi_bvalid && s_axi_bready)
                s_axi_bvalid <= 1'b0;
        end
    end

    // weight and activation registers (no reset: undefined until written)
    integer wi, wj, wb;
    always @(posedge s_axi_aclk) begin
        if (do_write && !busy_ext) begin
            for (wi = 0; wi < WW; wi = wi + 1)
                if (waddr_q == WEIGHT_WORD + wi)
                    for (wb = 0; wb < 4; wb = wb + 1)
                        if (wstrb_q[wb])
                            weight_regs[32*wi + 8*wb +: 8] <= wdata_q[8*wb +: 8];
            for (wj = 0; wj < AWN; wj = wj + 1)
                if (waddr_q == ACT_WORD + wj)
                    for (wb = 0; wb < 4; wb = wb + 1)
                        if (wstrb_q[wb])
                            act_regs[32*wj + 8*wb +: 8] <= wdata_q[8*wb +: 8];
        end
    end

    // ---------------- read channel ----------------
    wire [ADDR_W-1:2] raddr = s_axi_araddr[ADDR_W-1:2];
    reg  [31:0]       rd_mux;
    integer ri, rj, rk;

    always @* begin
        rd_mux = 32'd0;
        if (raddr == 1)
            rd_mux = {30'd0, result_valid & ~busy_ext, busy_ext};
        for (ri = 0; ri < WW; ri = ri + 1)
            if (raddr == WEIGHT_WORD + ri)
                rd_mux = weight_regs[32*ri +: 32];
        for (rj = 0; rj < AWN; rj = rj + 1)
            if (raddr == ACT_WORD + rj)
                rd_mux = act_regs[32*rj +: 32];
        for (rk = 0; rk < N; rk = rk + 1)
            if (raddr == RES_WORD + rk)
                rd_mux = {{(32-ACC){result[rk*ACC + ACC - 1]}}, result[rk*ACC +: ACC]};
    end

    assign s_axi_arready = ~s_axi_rvalid;

    always @(posedge s_axi_aclk) begin
        if (!s_axi_aresetn) begin
            s_axi_rvalid <= 1'b0;
        end else begin
            if (s_axi_arvalid && s_axi_arready) begin
                s_axi_rvalid <= 1'b1;
                s_axi_rdata  <= rd_mux;
            end
            if (s_axi_rvalid && s_axi_rready)
                s_axi_rvalid <= 1'b0;
        end
    end

endmodule
