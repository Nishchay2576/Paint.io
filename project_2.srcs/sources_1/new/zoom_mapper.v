`timescale 1ns / 1ps
module zoom_mapper #(
    parameter integer FB_W = 96,
    parameter integer FB_H = 64
)(
    input  wire [6:0]  px,        
    input  wire [6:0]  py,          
    input  wire [1:0]  zoom_shift,  
    input  wire [6:0]  view_x,      
    input  wire [6:0]  view_y,
    output wire [6:0]  fx,        
    output wire [6:0]  fy          
);
    assign fx = view_x + (px >> zoom_shift);
    assign fy = view_y + (py >> zoom_shift);
endmodule