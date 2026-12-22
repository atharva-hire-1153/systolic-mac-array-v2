// v2 systolic array: pe_grid + controller + per-column result capture.
// Plain Verilog-2001, flat ports.
//
// Two commands (one-cycle pulses, accepted only when idle):
//   start_load    : the NEXT N cycles load weights. Present one row of W per
//                   cycle on weight_col_in, BOTTOM row of W first.
//   start_compute : the NEXT 2N cycles are one compute pass. The caller
//                   applies the skew: row r's activation goes on act_row_in
//                   at compute cycle r (cycle 0 = first cycle after the
//                   pulse), and zeros at all other cycles.
//
// Weights stay in the PEs, so one start_load can be followed by many
// start_compute passes.
//
// Results: column c's answer is on the bottom PE during compute cycle N + c.
// A capture register per column latches it at exactly that cycle, so it
// cannot be overwritten when the pipeline keeps running (the v1 bug).
// result_valid goes low when a new command is accepted, and goes high and
// STAYS high after the last column is captured.
module systolic_array #(
    parameter N          = 4,
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH  = 2*DATA_WIDTH + $clog2(N)
)(
    input  wire                      clk,
    input  wire                      rst_n,          // synchronous, active low

    input  wire                      start_load,
    input  wire                      start_compute,

    input  wire [N*DATA_WIDTH-1:0]   weight_col_in,
    input  wire [N*DATA_WIDTH-1:0]   act_row_in,

    output reg  [N*ACC_WIDTH-1:0]    result_flat,
    output reg                       result_valid,
    output wire                      busy,

    // read-only phase information, used by a wrapper that feeds the array
    output wire                      loading,      // high during the N load cycles
    output wire                      computing,    // high during the 2N compute cycles
    output wire [$clog2(2*N)-1:0]    cycle_idx     // cycle number inside the phase
);

    localparam IDLE    = 2'd0;
    localparam LOAD    = 2'd1;
    localparam COMPUTE = 2'd2;

    localparam CNT_W = $clog2(2*N);      // counts 0 .. 2N-1

    reg [1:0]       state;
    reg [CNT_W-1:0] cnt;

    wire weight_en  = (state == LOAD);
    wire compute_en = (state == COMPUTE);
    assign busy = (state != IDLE);
    assign loading   = weight_en;
    assign computing = compute_en;
    assign cycle_idx = cnt;

    wire [N*ACC_WIDTH-1:0] grid_psum;

    pe_grid #(.N(N), .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)) u_grid (
        .clk            (clk),
        .rst_n          (rst_n),
        .weight_en      (weight_en),
        .compute_en     (compute_en),
        .weight_in_flat (weight_col_in),
        .act_in_flat    (act_row_in),
        .psum_out_flat  (grid_psum)
    );

    integer i;

    always @(posedge clk) begin
        if (!rst_n) begin
            state        <= IDLE;
            cnt          <= {CNT_W{1'b0}};
            result_valid <= 1'b0;
            result_flat  <= {N*ACC_WIDTH{1'b0}};
        end else begin
            case (state)
                IDLE: begin
                    if (start_load) begin
                        state        <= LOAD;
                        cnt          <= {CNT_W{1'b0}};
                        result_valid <= 1'b0;
                    end else if (start_compute) begin
                        state        <= COMPUTE;
                        cnt          <= {CNT_W{1'b0}};
                        result_valid <= 1'b0;
                    end
                end

                LOAD: begin
                    if (cnt == N - 1) state <= IDLE;
                    else              cnt   <= cnt + 1'b1;
                end

                COMPUTE: begin
                    // column i is captured at compute cycle N + i
                    for (i = 0; i < N; i = i + 1)
                        if (cnt == N + i)
                            result_flat[i*ACC_WIDTH +: ACC_WIDTH] <= grid_psum[i*ACC_WIDTH +: ACC_WIDTH];

                    if (cnt == 2*N - 1) begin
                        state        <= IDLE;
                        result_valid <= 1'b1;
                    end else begin
                        cnt <= cnt + 1'b1;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
