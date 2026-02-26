`timescale 1ns / 1ps

module menu_fsm #(
    parameter integer W = 96,
    parameter integer H = 64
)(
    input  wire        clk,
    input  wire        reset,
    input  wire        active_screen,    
    input  wire        cursor_update,    
    input  wire        cursor_click,     
    input  wire [6:0]  cursor_x,          
    input  wire [6:0]  cursor_y,          
    input  wire        welcome_done,
    output reg  [2:0]  ui_state,      
    output reg  [1:0]  file_sel,         
    output reg  [3:0]  active_tool,      
    output reg  [3:0]  shape_sel,         
    output reg  [15:0] color_sel,        
    output reg         cmd_save,
    output reg         cmd_back,
    output reg         cmd_undo,
    output reg         cmd_redo,
    output reg         color_pick_valid,  
    output reg [15:0]  color_pick_value,  
    output reg         right_screen_white
);

    localparam BOOT        = 3'd0;
    localparam WELCOME     = 3'd1;
    localparam FILES       = 3'd2;
    localparam CANVAS_MENU = 3'd3;
    localparam UI_COLOR    = 3'd4;

    localparam T_UNDO  = 4'd0;
    localparam T_PEN   = 4'd1;
    localparam T_ERASE = 4'd2;
    localparam T_LINE  = 4'd3;
    localparam T_FILL  = 4'd4;   // (unused now)
    localparam T_RECT  = 4'd5;
    localparam T_CIRC  = 4'd6;
    localparam T_REDO  = 4'd7;
    localparam C_WHITE = 16'hFFFF;
    localparam C_BLACK = 16'h0000;
    function [15:0] color_of;
        input [3:0] id;
        begin
            case (id)
                4'h0: color_of = 16'hF800; // red
                4'h1: color_of = 16'h07E0; // green
                4'h2: color_of = 16'h001F; // blue
                4'h3: color_of = 16'hFFE0; // yellow
                4'h4: color_of = 16'hF81F; // magenta
                4'h5: color_of = 16'h07FF; // cyan
                4'h6: color_of = 16'hFD20; // orange
                4'h7: color_of = 16'hAFE5; // pastel green
                4'h8: color_of = 16'hC618; // gray
                4'h9: color_of = 16'h0000; // black
                4'hA: color_of = 16'h8410; // dark gray
                4'hB: color_of = 16'h39E7; // slate
                4'hC: color_of = 16'hFFE5; // cream
                4'hD: color_of = 16'h79E0; // olive
                4'hE: color_of = 16'hAFE0; // mint
                4'hF: color_of = 16'h07E7; // aqua
                default: color_of = 16'h0000;
            endcase
        end
    endfunction
    function in_rect;
        input [6:0] x, y;
        input [6:0] x0, y0, x1, y1;
        begin
            in_rect = (x>=x0 && x<=x1 && y>=y0 && y<=y1);
        end
    endfunction

    reg sampled_click_prev;
    always @(posedge clk or posedge reset) begin
        if (reset) sampled_click_prev <= 1'b0;
        else if (cursor_update) sampled_click_prev <= cursor_click;
    end
    wire click_edge = cursor_update &&
                      cursor_click &&
                      !sampled_click_prev &&
                      (active_screen == 1'b0);

    // ===================== FILES view hit boxes =====================
    wire hit_slot0 = in_rect(cursor_x,cursor_y,  7'd6,  7'd6,  7'd46, 7'd30);
    wire hit_slot1 = in_rect(cursor_x,cursor_y,  7'd49, 7'd6,  7'd89, 7'd30);
    wire hit_slot2 = in_rect(cursor_x,cursor_y,  7'd6,  7'd33, 7'd46, 7'd57);
    wire hit_slot3 = in_rect(cursor_x,cursor_y,  7'd49, 7'd33, 7'd89, 7'd57);

    // ===================== CANVAS MENU LAYOUT =====================
    localparam [6:0] BK_X0 = 7'd1,  BK_Y0 = 7'd1,  BK_X1 = 7'd9, BK_Y1 = 7'd9;
    wire hit_back = in_rect(cursor_x, cursor_y, BK_X0, BK_Y0, BK_X1, BK_Y1);

    localparam [6:0] Xg0 = 7'd14;
    localparam [6:0] Yg0 = 7'd4;
    localparam [6:0] TW  = 7'd16;
    localparam [6:0] TH  = 7'd24;
    localparam [6:0] SX  = 7'd4;
    localparam [6:0] SY  = 7'd6;

    localparam [6:0] TX0 = Xg0;
    localparam [6:0] TX1 = Xg0 + (TW + SX);
    localparam [6:0] TX2 = Xg0 + (TW + SX)*2;
    localparam [6:0] TX3 = Xg0 + (TW + SX)*3;
    localparam [6:0] TY0 = Yg0;
    localparam [6:0] TY1 = Yg0 + (TH + SY);

    wire hit_t0 = in_rect(cursor_x, cursor_y, TX0, TY0, TX0+TW-1, TY0+TH-1); // pen
    wire hit_t1 = in_rect(cursor_x, cursor_y, TX1, TY0, TX1+TW-1, TY0+TH-1); // eraser
    wire hit_t2 = in_rect(cursor_x, cursor_y, TX2, TY0, TX2+TW-1, TY0+TH-1); // undo
    wire hit_t3 = in_rect(cursor_x, cursor_y, TX3, TY0, TX3+TW-1, TY0+TH-1); // redo
    wire hit_t4 = in_rect(cursor_x, cursor_y, TX0, TY1, TX0+TW-1, TY1+TH-1); // line
    wire hit_t5 = in_rect(cursor_x, cursor_y, TX1, TY1, TX1+TW-1, TY1+TH-1); // rect
    wire hit_t6 = in_rect(cursor_x, cursor_y, TX2, TY1, TX2+TW-1, TY1+TH-1); // circ
    wire hit_t7 = in_rect(cursor_x, cursor_y, TX3, TY1, TX3+TW-1, TY1+TH-1); // color page

    // ===================== COLOR PAGE GEOMETRY  =====================
    localparam [6:0] CP_G     = 7'd2;                        
    localparam [6:0] CP_X0    = BK_X1 + 7'd3;                 
    localparam [6:0] CP_Y0    = BK_Y1 + 7'd3;                 
    localparam [6:0] CP_X1    = 7'd95 - 7'd3;                 
    localparam [6:0] CP_Y1    = 7'd63 - 7'd3;                
    localparam [6:0] CP_W     = CP_X1 - CP_X0 + 7'd1;          
    localparam [6:0] CP_H     = CP_Y1 - CP_Y0 + 7'd1;        
    localparam [6:0] CP_TW    = (CP_W >= (7'd3*CP_G)) ? ((CP_W - 7'd3*CP_G) >> 2) : 7'd6;
    localparam [6:0] CP_TH    = (CP_H >= (7'd3*CP_G)) ? ((CP_H - 7'd3*CP_G) >> 2) : 7'd6;

    function [6:0] cp_x; input [1:0] col; begin
        cp_x = CP_X0 + col*(CP_TW + CP_G);
    end endfunction
    function [6:0] cp_y; input [1:0] row; begin
        cp_y = CP_Y0 + row*(CP_TH + CP_G);
    end endfunction

    wire hit_c_back = in_rect(cursor_x, cursor_y, BK_X0, BK_Y0, BK_X1, BK_Y1);
    reg [2:0] ui_prev;
    always @(posedge clk or posedge reset)
        if (reset) ui_prev <= 3'd0;
        else       ui_prev <= ui_state;

    wire enter_canvas_from_files = (ui_prev == WELCOME) && (ui_state == CANVAS_MENU);

    // ===================== FSM =====================
    integer r, c;
    reg hit_any_palette;
    reg [3:0] picked_idx;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            ui_state            <= BOOT;
            file_sel            <= 2'd0;
            active_tool         <= T_PEN;
            shape_sel           <= 4'd0;
            color_sel           <= C_BLACK;
            {cmd_save,cmd_back,cmd_undo,cmd_redo} <= 4'b0;
            right_screen_white  <= 1'b0;
            color_pick_valid    <= 1'b0;
            color_pick_value    <= C_BLACK;
        end else begin
            {cmd_save,cmd_back,cmd_undo,cmd_redo} <= 4'b0;
            color_pick_valid <= 1'b0;
            if (enter_canvas_from_files)
                active_tool <= T_PEN;
            case (ui_state)
                BOOT: begin
                    right_screen_white <= 1'b0;
                    ui_state <= WELCOME;
                end
                WELCOME: begin
                    right_screen_white <= 1'b0;
                    if (click_edge && welcome_done)
                        ui_state <= FILES;
                end
                FILES: begin
                    right_screen_white <= 1'b0;
                    if (click_edge) begin
                        if      (hit_slot0) begin file_sel <= 2'd0; ui_state <= CANVAS_MENU; right_screen_white <= 1'b1; end
                        else if (hit_slot1) begin file_sel <= 2'd1; ui_state <= CANVAS_MENU; right_screen_white <= 1'b1; end
                        else if (hit_slot2) begin file_sel <= 2'd2; ui_state <= CANVAS_MENU; right_screen_white <= 1'b1; end
                        else if (hit_slot3) begin file_sel <= 2'd3; ui_state <= CANVAS_MENU; right_screen_white <= 1'b1; end
                    end
                end
                CANVAS_MENU: begin
                    right_screen_white <= 1'b1; 
                    if (click_edge) begin
                        if (hit_back) begin
                            cmd_back           <= 1'b1;
                            ui_state           <= FILES;
                            right_screen_white <= 1'b0;
                        end else if (hit_t0) begin
                            active_tool <= T_PEN;   
                        end else if (hit_t1) begin
                            active_tool <= T_ERASE; 
                        end else if (hit_t2) begin
                            cmd_undo <= 1'b1;     
                        end else if (hit_t3) begin
                            cmd_redo <= 1'b1;         
                        end else if (hit_t4) begin
                            active_tool <= T_LINE;  
                        end else if (hit_t5) begin
                            active_tool <= T_RECT;   
                        end else if (hit_t6) begin
                            active_tool <= T_CIRC;  
                        end else if (hit_t7) begin
                            ui_state           <= UI_COLOR; 
                            right_screen_white <= 1'b1;     
                        end
                    end
                end

                UI_COLOR: begin
                    right_screen_white <= 1'b1; 

                    if (click_edge) begin
                        if (hit_c_back) begin
                            ui_state <= CANVAS_MENU;
                        end else 
                            begin
                            hit_any_palette = 1'b0;
                            picked_idx      = 4'd0;

                            for (r = 0; r < 4; r = r + 1) begin
                                for (c = 0; c < 4; c = c + 1) begin
                                    if (!hit_any_palette) begin
                                        if (in_rect(cursor_x, cursor_y,
                                                    cp_x(c[1:0]), cp_y(r[1:0]),
                                                    cp_x(c[1:0]) + CP_TW - 1,
                                                    cp_y(r[1:0]) + CP_TH - 1)) begin
                                            hit_any_palette = 1'b1;
                                            picked_idx      = {r[1:0], c[1:0]}; 
                                        end
                                    end
                                end
                            end

                            if (hit_any_palette) begin
                                color_pick_value <= color_of(picked_idx);
                                color_pick_valid <= 1'b1;  
                                ui_state <= CANVAS_MENU;
                            end
                        end
                    end
                end
                default: ui_state <= BOOT;
            endcase
        end
    end
endmodule
