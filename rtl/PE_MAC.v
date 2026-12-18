// v2 processing element (PE) for a weight-stationary INT8 systolic array.
// Plain Verilog-2001: no SystemVerilog constructs, no FPGA-specific attributes.
//
// Modes (priority: reset > weight_en > compute_en > hold):
//   weight_en  = 1 : load mode. weight_in is stored in weight_reg. The stored
//                    weight is always visible on weight_out, so weights shift
//                    down the column from PE to PE. act_out and psum_out hold.
//   compute_en = 1 : compute mode. act_in is registered to act_out, and
//                    psum_out <= psum_in + act_in * weight_reg.
//   neither        : everything holds its value.
//
// ACC_WIDTH must be at least 2*DATA_WIDTH + clog2(N) for an array with N
// rows, so the column sum cannot overflow. The default (19) is correct for
// DATA_WIDTH = 8 and N <= 8.
module pe #(
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH  = 19
)(
    input  wire                          clk,
    input  wire                          rst_n,       // synchronous, active low

    input  wire                          weight_en,
    input  wire                          compute_en,

    input  wire signed [DATA_WIDTH-1:0]  weight_in,
    input  wire signed [DATA_WIDTH-1:0]  act_in,
    input  wire signed [ACC_WIDTH-1:0]   psum_in,

    output reg  signed [DATA_WIDTH-1:0]  act_out,
    output reg  signed [ACC_WIDTH-1:0]   psum_out,
    output wire signed [DATA_WIDTH-1:0]  weight_out
);

    reg signed [DATA_WIDTH-1:0] weight_reg;

    assign weight_out = weight_reg;

    wire signed [2*DATA_WIDTH-1:0] product;
    assign product = act_in * weight_reg;

    // No reset in the sensitivity list: reset is synchronous.
    always @(posedge clk) begin
        if (!rst_n) begin
            weight_reg <= {DATA_WIDTH{1'b0}};
            act_out    <= {DATA_WIDTH{1'b0}};
            psum_out   <= {ACC_WIDTH{1'b0}};
        end else if (weight_en) begin
            weight_reg <= weight_in;
        end else if (compute_en) begin
            act_out  <= act_in;
            psum_out <= psum_in + product;
        end
    end

endmodule
