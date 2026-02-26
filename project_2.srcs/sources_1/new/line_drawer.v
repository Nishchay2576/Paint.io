`timescale 1ns / 1ps

module line_drawer #(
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
    reg [6:0] x0, y0, x1, y1;
    reg       have_anchor, start_req;
    localparam [1:0] S_IDLE=2'd0, S_INIT=2'd1, S_RUN=2'd2;
    reg [1:0] st;
    reg  signed [8:0] rx, ry; 
    reg  signed [8:0] tx, ty;   
    reg         [7:0] dx, dy;
    reg  signed [8:0] sx, sy;   
    reg  signed [9:0] err;  
    reg  signed [8:0] new_rx, new_ry;
    reg  signed [9:0] new_err;

    assign busy = (st != S_IDLE);
    function [6:0] clamp_x;
        input [6:0] v;
        begin
            clamp_x = (v > (W-1)) ? (W-1) : v;
        end
    endfunction
    function [6:0] clamp_y;
        input [6:0] v;
        begin
            clamp_y = (v > (H-1)) ? (H-1) : v;
        end
    endfunction
    always @(posedge clk) begin
        if (reset) begin
            click_q <= 1'b0;

            x0<=0; y0<=0; x1<=0; y1<=0;
            have_anchor <= 1'b0;
            start_req   <= 1'b0;

            st <= S_IDLE;
            rx <= 9'sd0; ry <= 9'sd0; tx <= 9'sd0; ty <= 9'sd0;
            dx <= 8'd0; dy <= 8'd0; sx <= 9'sd0; sy <= 9'sd0; err <= 10'sd0;

            new_rx <= 9'sd0; new_ry <= 9'sd0; new_err <= 10'sd0;

            draw_x <= 7'd0; draw_y <= 7'd0; draw_color <= 16'h0000; draw_en <= 1'b0;
        end else begin
            click_q <= click;
            draw_en <= 1'b0;
            if (enable && tool_active) begin
                if (click_rise) begin
                    x0 <= clamp_x(cur_x);
                    y0 <= clamp_y(cur_y);
                    have_anchor <= 1'b1;
                end
                if (click_fall && have_anchor) begin
                    x1 <= clamp_x(cur_x);
                    y1 <= clamp_y(cur_y);
                    start_req <= 1'b1;    
                end
            end else begin
                have_anchor <= 1'b0;
                start_req   <= 1'b0;
            end

            case (st)
                S_IDLE: begin
                    if (enable && tool_active && start_req) begin
                        rx <= $signed({1'b0, x0});
                        ry <= $signed({1'b0, y0});
                        tx <= $signed({1'b0, x1});
                        ty <= $signed({1'b0, y1});
                        dx <= (x1 >= x0) ? (x1 - x0) : (x0 - x1);
                        dy <= (y1 >= y0) ? (y1 - y0) : (y0 - y1);
                        sx <= (x1 >= x0) ? 9'sd1 : -9'sd1;
                        sy <= (y1 >= y0) ? 9'sd1 : -9'sd1;
                        err <= $signed({2'b00, ((x1>=x0)?(x1-x0):(x0-x1))})
                             - $signed({2'b00, ((y1>=y0)?(y1-y0):(y0-y1))});

                        draw_color <= color_in;
                        start_req  <= 1'b0;
                        st <= S_INIT;
                    end
                end

                S_INIT: begin
                    if (!fb_busy) begin
                        if ((rx >= 0) && (rx < W) && (ry >= 0) && (ry < H)) begin
                            draw_x  <= rx[6:0];
                            draw_y  <= ry[6:0];
                            draw_en <= 1'b1;
                        end
                        st <= S_RUN;
                    end
                end

                S_RUN: begin
                    if ((rx == tx) && (ry == ty)) begin
                        st <= S_IDLE;
                    end else if (!fb_busy) begin
                        new_rx  = rx;
                        new_ry  = ry;
                        new_err = err;
                        if ((err <<< 1) > -$signed({2'b00,dy})) begin
                            new_err = new_err - $signed({2'b00,dy});
                            if ( (sx > 0 && rx < (W-1)) || (sx < 0 && rx > 0) )
                                new_rx = rx + sx;
                            else begin
                            end
                        end

                        if ((err <<< 1) < $signed({2'b00,dx})) begin
                            new_err = new_err + $signed({2'b00,dx});
                            if ( (sy > 0 && ry < (H-1)) || (sy < 0 && ry > 0) )
                                new_ry = ry + sy;
                            else begin
                            end
                        end
                        rx <= new_rx;
                        ry <= new_ry;
                        err <= new_err;
                        if ((new_rx >= 0) && (new_rx < W) && (new_ry >= 0) && (new_ry < H)) begin
                            draw_x  <= new_rx[6:0];
                            draw_y  <= new_ry[6:0];
                            draw_en <= 1'b1;
                        end
                        if ((new_rx == rx) && (new_ry == ry)) begin
                            st <= S_IDLE;
                        end
                    end
                end
                default: st <= S_IDLE;
            endcase
        end
    end
endmodule