`timescale 1ns / 1ps
module circle_drawer #(
    parameter integer W = 96,
    parameter integer H = 64
)(
    input  wire        clk,        
    input  wire        reset,
    input  wire        enable,     
    input  wire        tool_active,
    input  wire        click,     
    input  wire [6:0]  cur_x,      
    input  wire [6:0]  cur_y,
    input  wire        fb_busy,
    input  wire [15:0] color_in,

    output reg  [6:0]  draw_x,
    output reg  [6:0]  draw_y,
    output reg  [15:0] draw_color,
    output reg         draw_en,
    output wire        busy
);
    reg click_q;
    wire click_rise =  click & ~click_q;
    wire click_fall = ~click &  click_q;
    reg [6:0] cx, cy, px, py;
    reg       have_center, start_req;
    localparam [1:0] S_IDLE=2'd0, S_INIT=2'd1, S_RUN=2'd2;
    reg [1:0] st;

    reg  signed [8:0] x;    
    reg  signed [8:0] y;     
    reg  signed [9:0] err; 
    reg         [7:0] r;
    reg  [2:0]  oct;       
    reg [15:0] color_reg;

    assign busy = (st != S_IDLE);
    function [6:0] clamp_x; input [6:0] v; begin clamp_x = (v > (W-1)) ? (W-1) : v; end endfunction
    function [6:0] clamp_y; input [6:0] v; begin clamp_y = (v > (H-1)) ? (H-1) : v; end endfunction
    function [7:0] abs7; input [6:0] a,b; begin abs7 = (a>=b) ? (a-b) : (b-a); end endfunction

    wire signed [9:0] cx_s = $signed({1'b0,cx});
    wire signed [9:0] cy_s = $signed({1'b0,cy});

    reg  signed [9:0] ox, oy;
    always @(*) begin
        case (oct)
            3'd0: begin ox = cx_s + x; oy = cy_s + y; end
            3'd1: begin ox = cx_s + y; oy = cy_s + x; end
            3'd2: begin ox = cx_s - y; oy = cy_s + x; end
            3'd3: begin ox = cx_s - x; oy = cy_s + y; end
            3'd4: begin ox = cx_s - x; oy = cy_s - y; end
            3'd5: begin ox = cx_s - y; oy = cy_s - x; end
            3'd6: begin ox = cx_s + y; oy = cy_s - x; end
            default: begin ox = cx_s + x; oy = cy_s - y; end 
        endcase
    end

    wire inb = (ox >= 0) && (ox < W) && (oy >= 0) && (oy < H);
    wire ring_done = (x < y);

    always @(posedge clk) begin
        if (reset) begin
            click_q <= 1'b0;
            cx<=0; cy<=0; px<=0; py<=0;
            have_center <= 1'b0; start_req <= 1'b0;

            st <= S_IDLE;
            x <= 0; y <= 0; err <= 0; r <= 0; oct <= 3'd0;

            draw_x <= 0; draw_y <= 0; draw_en <= 1'b0; draw_color <= 16'h0000;
            color_reg <= 16'h0000;
        end else begin
            click_q <= click;
            draw_en <= 1'b0;
            if (enable && tool_active) begin
                if (click_rise) begin
                    cx <= clamp_x(cur_x);
                    cy <= clamp_y(cur_y);
                    have_center <= 1'b1;
                end
                if (click_fall && have_center) begin
                    px <= clamp_x(cur_x);
                    py <= clamp_y(cur_y);
                    start_req <= 1'b1;
                end
            end else begin
                have_center <= 1'b0;
                start_req   <= 1'b0;
            end

            case (st)
                S_IDLE: begin
                    if (enable && tool_active && start_req) begin
                        r   <= (abs7(px,cx) >= abs7(py,cy)) ? abs7(px,cx) : abs7(py,cy);
                        x   <= $signed({1'b0, (abs7(px,cx) >= abs7(py,cy)) ? abs7(px,cx) : abs7(py,cy)});
                        y   <= 9'sd0;
                        err <= 10'sd1 - $signed({2'b00, (abs7(px,cx) >= abs7(py,cy)) ? abs7(px,cx) : abs7(py,cy)});
                        oct <= 3'd0;
                        color_reg <= color_in; 
                        start_req <= 1'b0;
                        st <= S_INIT;
                    end
                end
                S_INIT: begin
                    if (!fb_busy) begin
                        if (inb) begin
                            draw_x    <= ox[6:0];
                            draw_y    <= oy[6:0];
                            draw_color<= color_reg;
                            draw_en   <= 1'b1;
                        end
                        if (oct == 3'd7) begin
                            if (ring_done) begin
                                st <= S_IDLE; 
                            end else begin
                                // y++
                                y   <= y + 9'sd1;
                                if (err < 0) begin
                                    err <= err + ($signed({2'b00, (y + 9'sd1)}) <<< 1) + 10'sd1 - 10'sd1; 
                                end else begin
                                    x   <= x - 9'sd1;
                                    err <= err + (($signed({2'b00, y}) <<< 1) - ($signed({2'b00, x}) <<< 1) + 10'sd1);
                                end
                                oct <= 3'd0;
                                st  <= S_INIT;
                            end
                        end else begin
                            oct <= oct + 3'd1;
                            st  <= S_INIT;
                        end
                    end
                end
                default: st <= S_IDLE;
            endcase
        end
    end
endmodule
