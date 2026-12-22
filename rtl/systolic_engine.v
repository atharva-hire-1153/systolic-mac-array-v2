// Engine A: flat matrix in, flat results out. One input vector per pass.
// Plain Verilog-2001. Wraps systolic_array and does the work a testbench used to do:
//   - load: feeds the rows of weight_matrix, BOTTOM row first, one per cycle,
//     by selecting with the core's cycle counter
//   - compute: no skew logic is needed. Every PE passes its activation to the right
//     one cycle later, so a vector that is HELD steady during the pass reaches
//     column c exactly c cycles after row 0, which is the alignment the partial
//     sums need. Row r only needs act_vector[r] to be valid at compute cycle r.
//
// Sender rule: after start_load keep weight_matrix stable until busy has gone high
// and low again; after start_compute do the same with act_vector.
// (busy rises in the cycle after the pulse.) See docs/engine-interface.md.
//
// Flat layouts (element i of a bus at bits [i*WIDTH +: WIDTH]):
//   weight_matrix : row-major, element (r,c) at [(r*N + c)*DATA_WIDTH +: DATA_WIDTH]
//   act_vector    : element r = activation for row r
//   result        : element c = sum over r of act_vector[r] * weight_matrix[r][c]
module systolic_engine #(
    parameter N          = 4,
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH  = 2*DATA_WIDTH + $clog2(N)
)(
    input  wire                         clk,
    input  wire                         rst_n,        // synchronous, active low

    input  wire                         start_load,   // one-cycle pulse, accepted when busy = 0
    input  wire [N*N*DATA_WIDTH-1:0]    weight_matrix,
    input  wire                         start_compute,// one-cycle pulse, accepted when busy = 0
    input  wire [N*DATA_WIDTH-1:0]      act_vector,

    output wire [N*ACC_WIDTH-1:0]       result,
    output wire                         result_valid, // stays high until the next command
    output wire                         busy
);

    wire                    loading;
    wire [$clog2(2*N)-1:0]  cycle_idx;

    reg  [N*DATA_WIDTH-1:0] weight_row;   // the matrix row fed to the array this cycle
    integer wi;

    // Load cycle k feeds matrix row N-1-k, so row i is fed when cycle_idx == N-1-i.
    always @* begin
        weight_row = {N*DATA_WIDTH{1'b0}};
        for (wi = 0; wi < N; wi = wi + 1)
            if (loading && cycle_idx == N - 1 - wi)
                weight_row = weight_matrix[wi*N*DATA_WIDTH +: N*DATA_WIDTH];
    end

    // Activations: the held vector goes straight in. The array's own one-cycle
    // activation registers provide the skew (see the header comment).
    wire [N*DATA_WIDTH-1:0] act_row = act_vector;

    systolic_array #(.N(N), .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)) u_core (
        .clk           (clk),
        .rst_n         (rst_n),
        .start_load    (start_load),
        .start_compute (start_compute),
        .weight_col_in (weight_row),
        .act_row_in    (act_row),
        .result_flat   (result),
        .result_valid  (result_valid),
        .busy          (busy),
        .loading       (loading),
        .computing     (),
        .cycle_idx     (cycle_idx)
    );

endmodule
