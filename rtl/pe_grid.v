// N x N grid of PEs (datapath only, no controller).
// Plain Verilog-2001, all ports are flat bit-vectors.
//
// Dataflow (weight stationary):
//   - activations enter on the left edge (one per row) and move right
//     one PE per cycle
//   - partial sums start at 0 on the top edge and move down one PE per cycle
//   - weights enter on the top edge (one per column) and shift down one row
//     per cycle while weight_en is high; feed the BOTTOM row of W first
//
// Flat bus layout (element i occupies bits [i*WIDTH +: WIDTH]):
//   weight_in_flat : element c = weight for column c
//   act_in_flat    : element r = activation for row r (caller applies the skew)
//   psum_out_flat  : element c = bottom-row partial sum of column c
//
// ACC_WIDTH defaults to 2*DATA_WIDTH + clog2(N), the smallest width that
// cannot overflow (see design-rationale D2).
module pe_grid #(
    parameter N          = 4,
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH  = 2*DATA_WIDTH + $clog2(N)
)(
    input  wire                       clk,
    input  wire                       rst_n,
    input  wire                       weight_en,
    input  wire                       compute_en,
    input  wire [N*DATA_WIDTH-1:0]    weight_in_flat,
    input  wire [N*DATA_WIDTH-1:0]    act_in_flat,
    output wire [N*ACC_WIDTH-1:0]     psum_out_flat
);

    // Outputs of every PE, packed. PE (r,c) is element r*N + c.
    wire [N*N*DATA_WIDTH-1:0] act_bus;
    wire [N*N*DATA_WIDTH-1:0] wgt_bus;
    wire [N*N*ACC_WIDTH-1:0]  psum_bus;

    genvar r, c;
    generate
        for (r = 0; r < N; r = r + 1) begin : ROW
            for (c = 0; c < N; c = c + 1) begin : COL

                // What this PE receives
                wire [DATA_WIDTH-1:0] w_in;
                wire [DATA_WIDTH-1:0] a_in;
                wire [ACC_WIDTH-1:0]  p_in;

                // weights and partial sums come from above (or the top edge)
                if (r == 0) begin : TOP_EDGE
                    assign w_in = weight_in_flat[c*DATA_WIDTH +: DATA_WIDTH];
                    assign p_in = {ACC_WIDTH{1'b0}};
                end else begin : FROM_ABOVE
                    assign w_in = wgt_bus [((r-1)*N + c)*DATA_WIDTH +: DATA_WIDTH];
                    assign p_in = psum_bus[((r-1)*N + c)*ACC_WIDTH  +: ACC_WIDTH];
                end

                // activations come from the left (or the left edge)
                if (c == 0) begin : LEFT_EDGE
                    assign a_in = act_in_flat[r*DATA_WIDTH +: DATA_WIDTH];
                end else begin : FROM_LEFT
                    assign a_in = act_bus[(r*N + c - 1)*DATA_WIDTH +: DATA_WIDTH];
                end

                pe #(.DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)) u_pe (
                    .clk        (clk),
                    .rst_n      (rst_n),
                    .weight_en  (weight_en),
                    .compute_en (compute_en),
                    .weight_in  (w_in),
                    .act_in     (a_in),
                    .psum_in    (p_in),
                    .act_out    (act_bus [(r*N + c)*DATA_WIDTH +: DATA_WIDTH]),
                    .psum_out   (psum_bus[(r*N + c)*ACC_WIDTH  +: ACC_WIDTH]),
                    .weight_out (wgt_bus [(r*N + c)*DATA_WIDTH +: DATA_WIDTH])
                );
            end
        end

        // bottom row of PEs gives the column results
        for (c = 0; c < N; c = c + 1) begin : OUT
            assign psum_out_flat[c*ACC_WIDTH +: ACC_WIDTH] =
                   psum_bus[((N-1)*N + c)*ACC_WIDTH +: ACC_WIDTH];
        end
    endgenerate

endmodule
