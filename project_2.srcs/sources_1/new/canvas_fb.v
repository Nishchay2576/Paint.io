`timescale 1ns / 1ps
module canvas_fb #(
    parameter integer W = 96,
    parameter integer H = 64
)(
    input  wire        clk,          
    input  wire [6:0]  draw_x,      
    input  wire [6:0]  draw_y,       
    input  wire [15:0] draw_color,  
    input  wire        draw_en,      
    input  wire [3:0]  brush_size,    
    input  wire        led_en,        
    output reg  [15:0] led,           
    input  wire [12:0] rd_addr,     
    output reg  [15:0] rd_data,      
    input  wire [12:0] rd_addr_b,    
    output reg  [15:0] rd_data_b,    
    input  wire        clear,      
    input  wire [15:0] clear_color,   
    output reg         busy        
);
    localparam integer NPIX = W * H;
    reg [15:0] mem [0:NPIX-1];
    reg        clr_run  = 1'b0;
    reg [12:0] clr_addr = 13'd0;
    reg        paint_run      = 1'b0;
    reg [6:0]  p_base_x       = 7'd0;
    reg [6:0]  p_base_y       = 7'd0;
    reg [15:0] p_color        = 16'h0000;
    reg [3:0]  p_size         = 4'd1;     
    reg [3:0]  p_idx_x        = 4'd0;       
    reg [3:0]  p_idx_y        = 4'd0;      
    reg        wr_do;
    reg [12:0] wr_addr;
    reg [15:0] wr_data;

    function [12:0] addr_of;
        input [6:0] x;
        input [6:0] y;
        begin
            addr_of = (y * W) + x;
        end
    endfunction

    // Bounds check
    function in_bounds_xy;
        input [6:0] x;
        input [6:0] y;
        begin
            in_bounds_xy = (x < W[6:0]) && (y < H[6:0]);
        end
    endfunction

    // ======== LED one-hot from brush_size (1..10) ========
    reg [15:0] led_next;
    always @(*) begin
        led_next = 16'h0000;
        if (led_en) begin
            if (brush_size >= 4'd1 && brush_size <= 4'd10)
                led_next[brush_size - 1] = 1'b1;  
        end
    end

    wire [3:0]  safe_size = (brush_size > 4'd10) ? 4'd10 : brush_size;
    wire signed [7:0] half_off = $signed({4'd0, (safe_size - 4'd1) >> 1});
    wire signed [8:0] raw_base_x = $signed({2'b00, draw_x}) - half_off;
    wire signed [8:0] raw_base_y = $signed({2'b00, draw_y}) - half_off;

    // ======================= Main sequential =======================
    always @(posedge clk) begin
        led <= led_next;
        if (clear && !clr_run && !paint_run) begin
            clr_run  <= 1'b1;
            clr_addr <= 13'd0;
        end
        wr_do   <= 1'b0;
        wr_addr <= 13'd0;
        wr_data <= 16'h0000;
        if (clr_run) begin
            wr_do   <= 1'b1;
            wr_addr <= clr_addr;
            wr_data <= clear_color;

            clr_addr <= clr_addr + 13'd1;
            if (clr_addr == NPIX-1)
                clr_run <= 1'b0;
        end else begin
            // ------------------ DRAW LOGIC ------------------
            if (paint_run) begin
                if (in_bounds_xy(p_base_x + p_idx_x, p_base_y + p_idx_y)) begin
                    wr_do   <= 1'b1;
                    wr_addr <= addr_of(p_base_x + p_idx_x, p_base_y + p_idx_y);
                    wr_data <= p_color;
                end
                if (p_idx_x + 4'd1 < p_size) begin
                    p_idx_x <= p_idx_x + 4'd1;
                end else begin
                    p_idx_x <= 4'd0;
                    if (p_idx_y + 4'd1 < p_size) begin
                        p_idx_y <= p_idx_y + 4'd1;
                    end else begin
                        p_idx_y   <= 4'd0;
                        paint_run <= 1'b0;
                    end
                end
            end
            else if (draw_en) begin
                if (brush_size == 4'd1) begin
                    if (in_bounds_xy(draw_x, draw_y)) begin
                        wr_do   <= 1'b1;
                        wr_addr <= addr_of(draw_x, draw_y);
                        wr_data <= draw_color;
                    end
                end
                else begin
                    p_color <= draw_color;
                    p_size  <= safe_size;
                    if (raw_base_x < 9'sd0) p_base_x <= 7'd0;
                    else                    p_base_x <= raw_base_x[6:0];
                    if (raw_base_y < 9'sd0) p_base_y <= 7'd0;
                    else                    p_base_y <= raw_base_y[6:0];
                    p_idx_x   <= 4'd0;
                    p_idx_y   <= 4'd0;
                    paint_run <= 1'b1;
                end
            end
        end
        if (wr_do)
            mem[wr_addr] <= wr_data;
        rd_data <= mem[rd_addr]; 
        rd_data_b <= mem[rd_addr_b]; 
        busy    <= clr_run;
    end
endmodule