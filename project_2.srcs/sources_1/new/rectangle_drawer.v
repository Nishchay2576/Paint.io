`timescale 1ns / 1ps
module rectangle_drawer #(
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
    reg [6:0] xmin, xmax, ymin, ymax;
    reg [6:0] ix, iy;
    localparam [2:0] S_IDLE  = 3'd0,
                     S_PREP  = 3'd1,
                     S_TOP   = 3'd2,
                     S_BOTTOM= 3'd3,
                     S_LEFT  = 3'd4,
                     S_RIGHT = 3'd5;
    reg [2:0] st;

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
    function [6:0] min7; input [6:0] a,b; begin min7 = (a<=b)?a:b; end endfunction
    function [6:0] max7; input [6:0] a,b; begin max7 = (a>=b)?a:b; end endfunction

    always @(posedge clk) begin
        if (reset) begin
            click_q <= 1'b0;
            x0<=0; y0<=0; x1<=0; y1<=0;
            have_anchor <= 1'b0;
            start_req   <= 1'b0;

            xmin<=0; xmax<=0; ymin<=0; ymax<=0;
            ix<=0; iy<=0;

            st <= S_IDLE;
            draw_x <= 0; draw_y <= 0; draw_color <= 16'h0000; draw_en <= 1'b0;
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
                        xmin <= min7(x0,x1);
                        xmax <= max7(x0,x1);
                        ymin <= min7(y0,y1);
                        ymax <= max7(y0,y1);
                        draw_color <= color_in;
                        start_req <= 1'b0;
                        st <= S_PREP;
                    end
                end

                S_PREP: begin
                    if (!fb_busy) begin
                        ix <= xmin;
                        iy <= ymin;
                        st <= S_TOP;
                    end
                end
                S_TOP: begin
                    if (!fb_busy) begin
                        draw_x <= ix;
                        draw_y <= iy;       
                        draw_en <= 1'b1;
                        if (ix == xmax) begin
                            ix <= xmin;
                            iy <= ymax;
                            st <= S_BOTTOM;
                        end else begin
                            ix <= ix + 7'd1;
                        end
                    end
                end
                S_BOTTOM: begin
                    if (!fb_busy) begin
                        draw_x <= ix;
                        draw_y <= iy;      
                        draw_en <= 1'b1;
                        if (ix == xmax) begin
                            ix <= xmin;
                            iy <= (ymin == ymax) ? ymin : (ymin + 7'd1);
                            st <= S_LEFT;
                        end else begin
                            ix <= ix + 7'd1;
                        end
                    end
                end
                S_LEFT: begin
                    if (!fb_busy) begin
                        if ((ymax > ymin) && (iy < ymax)) begin
                            draw_x <= ix;           
                            draw_y <= iy;
                            draw_en <= 1'b1;
                        end
                        if ((ymax <= ymin) || (iy == (ymax - 7'd1))) begin
                            ix <= xmax;
                            iy <= (ymin == ymax) ? ymin : (ymin + 7'd1);
                            st <= S_RIGHT;
                        end else begin
                            iy <= iy + 7'd1;
                        end
                    end
                end
                S_RIGHT: begin
                    if (!fb_busy) begin
                        if ((ymax > ymin) && (iy < ymax)) begin
                            draw_x <= ix;          
                            draw_y <= iy;
                            draw_en <= 1'b1;
                        end
                        if ((ymax <= ymin) || (iy == (ymax - 7'd1))) begin
                            st <= S_IDLE;
                        end else begin
                            iy <= iy + 7'd1;
                        end
                    end
                end
                default: st <= S_IDLE;
            endcase
        end
    end
endmodule
