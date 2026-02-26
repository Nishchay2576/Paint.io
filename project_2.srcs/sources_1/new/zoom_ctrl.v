`timescale 1ns / 1ps
module zoom_ctrl #(
    parameter integer FB_W = 96,   
    parameter integer FB_H = 64  
)(
    input  wire        clk,
    input  wire        reset,
    input  wire        active_screen,   
    input  wire        zoom_in_pulse,          
    input  wire        zoom_out_pulse,    
    input  wire        cursor_update,        
    input  wire [6:0]  cursor_x,            
    input  wire [6:0]  cursor_y,            
    input  wire signed [3:0] wheel_delta,     
    output reg  [1:0]  zoom_shift,             // 0:1x, 1:2x, 2:4x
    output reg  [6:0]  view_x,                 // top-left x in framebuffer coords
    output reg  [6:0]  view_y                  // top-left y in framebuffer coords
);

    function [6:0] clamp7;
        input integer val, lo, hi;
        begin
            if (val < lo) clamp7 = lo[6:0];
            else if (val > hi) clamp7 = hi[6:0];
            else clamp7 = val[6:0];
        end
    endfunction

    reg [6:0] fx_hold, fy_hold;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            fx_hold <= 7'd48;
            fy_hold <= 7'd32;
        end else if (cursor_update) begin
            fx_hold <= view_x + (cursor_x >> zoom_shift);
            fy_hold <= view_y + (cursor_y >> zoom_shift);
        end
    end

    wire [6:0] vis_w = (FB_W >> zoom_shift);
    wire [6:0] vis_h = (FB_H >> zoom_shift);
    wire want_in  = (active_screen == 1'b0) && 
                    (zoom_in_pulse  || (wheel_delta > 0));
    wire want_out = (active_screen == 1'b0) && 
                    (zoom_out_pulse || (wheel_delta < 0));
    wire [1:0] next_zoom_up   = (zoom_shift == 2) ? 2 : zoom_shift + 1;
    wire [1:0] next_zoom_down = (zoom_shift == 0) ? 0 : zoom_shift - 1;
    integer new_vx, new_vy;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            zoom_shift <= 2'd0;   
            view_x     <= 7'd0;
            view_y     <= 7'd0;
        end else begin
            if (want_in && zoom_shift != 2) begin
                zoom_shift <= next_zoom_up;
                new_vx = fx_hold - (cursor_x >> next_zoom_up);
                new_vy = fy_hold - (cursor_y >> next_zoom_up);
                view_x <= clamp7(new_vx, 0, FB_W - (FB_W >> next_zoom_up));
                view_y <= clamp7(new_vy, 0, FB_H - (FB_H >> next_zoom_up));
            end else if (want_out && zoom_shift != 0) begin
                zoom_shift <= next_zoom_down;
                new_vx = fx_hold - (cursor_x >> next_zoom_down);
                new_vy = fy_hold - (cursor_y >> next_zoom_down);
                view_x <= clamp7(new_vx, 0, FB_W - (FB_W >> next_zoom_down));
                view_y <= clamp7(new_vy, 0, FB_H - (FB_H >> next_zoom_down));
            end else begin
                view_x <= clamp7(view_x, 0, FB_W - vis_w);
                view_y <= clamp7(view_y, 0, FB_H - vis_h);
            end
        end
    end
endmodule
