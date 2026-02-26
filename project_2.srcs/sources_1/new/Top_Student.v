`timescale 1ns / 1ps

module clock_divider (
input  clk_in,
input  [31:0] divisor_in,
output reg clk_out
);
reg [31:0] count = 0;
initial clk_out = 1'b0;
always @(posedge clk_in) begin
count   <= (count == divisor_in) ? 0 : count + 1;
clk_out <= (count == divisor_in) ? ~clk_out : clk_out;
end
endmodule

// ===========================================================
//                        TOP STUDENT
// ===========================================================
module Top_Student(
input  wire clk,         // 100 MHz
input  wire btnL,
input  wire btnR,
input  wire btnU,         // brush size up
input  wire btnD,         // brush size down
input  wire [15:0] sw,    // NEW: Switch inputs
output wire [15:0] led,
output reg  [3:0] an,
output reg  [7:0] seg,
inout  wire ps2_clk,
inout  wire ps2_data,
output wire [7:0] JA,     // LEFT OLED (menu)
output wire [7:0] JB      // RIGHT OLED (canvas)
);

assign led[15] = sw[15];
assign led[14] = sw[14];

// ---------------- Clock divider (6.25 MHz) ----------------
wire clk6p25;
clock_divider u_div_oled (
    .clk_in     (clk),
    .divisor_in (7),
    .clk_out    (clk6p25)
);

// ---------------- Buttons ----------------
wire l_pulse, r_pulse, u_pulse, d_pulse;
btn_debouncer #(.CLK_FREQ_HZ(100_000_000), .DEBOUNCE_MS(10)) u_dbL (
    .clk(clk), .rst_n(1'b1), .btn_in(btnL),
    .btn_state(), .btn_pulse(l_pulse)
);
btn_debouncer #(.CLK_FREQ_HZ(100_000_000), .DEBOUNCE_MS(10)) u_dbR (
    .clk(clk), .rst_n(1'b1), .btn_in(btnR),
    .btn_state(), .btn_pulse(r_pulse)
);
btn_debouncer #(.CLK_FREQ_HZ(100_000_000), .DEBOUNCE_MS(10)) u_dbU (
    .clk(clk), .rst_n(1'b1), .btn_in(btnU),
    .btn_state(), .btn_pulse(u_pulse)
);
btn_debouncer #(.CLK_FREQ_HZ(100_000_000), .DEBOUNCE_MS(10)) u_dbD (
    .clk(clk), .rst_n(1'b1), .btn_in(btnD),
    .btn_state(), .btn_pulse(d_pulse)
);

// ---------------- Screen controller ----------------
wire active_screen; // 0 = LEFT, 1 = RIGHT
screen_controller u_sc (
    .clk(clk),
    .reset(1'b0),
    .btnL_pulse(l_pulse),
    .btnR_pulse(r_pulse),
    .frame_sync(1'b1),
    .active_screen(active_screen),
    .left_screen_en(),
    .right_screen_en()
);

// ---------------- Mouse controller ----------------
wire [11:0] xpos_raw, ypos_raw;
wire [3:0]  zpos_raw;
wire mouse_left, mouse_mid, mouse_right;
wire mouse_evt;

MouseCtl u_mouse (
    .clk(clk),
    .rst(1'b0),
    .xpos(xpos_raw),
    .ypos(ypos_raw),
    .zpos(zpos_raw),
    .left(mouse_left),
    .middle(mouse_mid),
    .right(mouse_right),
    .new_event(mouse_evt),
    .value(12'd0), .setx(1'b0), .sety(1'b0),
    .setmax_x(1'b0), .setmax_y(1'b0),
    .ps2_clk(ps2_clk),
    .ps2_data(ps2_data)
);

// ---------------- Cursor controller ----------------
wire [6:0] cursor_x, cursor_y;
wire       cursor_update, cursor_click;
cursor_controller u_cursor (
    .clk(clk),
    .reset(1'b0),
    .xpos_raw(xpos_raw),
    .ypos_raw(ypos_raw),
    .mouse_left(mouse_left),
    .new_event(mouse_evt),
    .active_screen(active_screen),
    .cursor_x(cursor_x),
    .cursor_y(cursor_y),
    .cursor_click(cursor_click),
    .cursor_update(cursor_update)
);

// ---------------- Zoom control ----------------
wire signed [3:0] wheel4 = zpos_raw;
wire zoom_in_pulse  = (active_screen == 1'b1) && mouse_evt && (wheel4 > 0);
wire zoom_out_pulse = (active_screen == 1'b1) && mouse_evt && (wheel4 < 0);

wire [1:0] zoom_shift;
wire [6:0] view_x, view_y;
zoom_ctrl #(.FB_W(96), .FB_H(64)) u_zoom (
    .clk            (clk),
    .reset          (1'b0),
    .zoom_in_pulse  (zoom_in_pulse),
    .zoom_out_pulse (zoom_out_pulse),
    .cursor_update  (cursor_update),
    .cursor_x       (cursor_x),
    .cursor_y       (cursor_y),
    .zoom_shift     (zoom_shift),
    .view_x         (view_x),
    .view_y         (view_y)
);

// ---------------- Menu FSM ----------------
wire [2:0]  ui_state;
wire [1:0]  file_sel;
wire [3:0]  active_tool, shape_sel;
wire [15:0] color_sel;
wire        cmd_save, cmd_back, cmd_undo, cmd_redo;
wire        color_pick_valid;
wire [15:0] color_pick_value;
wire        right_screen_white_raw;

wire welcome_done_clk;

menu_fsm u_menu (
    .clk                (clk),
    .reset              (1'b0),
    .active_screen      (active_screen),
    .cursor_update      (cursor_update),
    .cursor_click       (cursor_click),
    .cursor_x           (cursor_x),
    .cursor_y           (cursor_y),
    .welcome_done       (welcome_done_clk),
    .ui_state           (ui_state),
    .file_sel           (file_sel),
    .active_tool        (active_tool),
    .shape_sel          (shape_sel),
    .color_sel          (color_sel),
    .cmd_save           (cmd_save),
    .cmd_back           (cmd_back),
    .cmd_undo           (cmd_undo),
    .cmd_redo           (cmd_redo),
    .color_pick_valid   (color_pick_valid),
    .color_pick_value   (color_pick_value),
    .right_screen_white (right_screen_white_raw)
);

// Sync right_screen_white into 6.25MHz domain
reg rsw_cdc1 = 1'b0, rsw_cdc2 = 1'b0;
always @(posedge clk6p25) begin
    rsw_cdc1 <= right_screen_white_raw;
    rsw_cdc2 <= rsw_cdc1;
end
wire right_screen_white_6m25 = rsw_cdc2;

// ---------------- Color LUT ----------------
function [15:0] color_of;
    input [3:0] id;
    begin
        case (id)
            4'h0: color_of = 16'hF800; // RED
            4'h1: color_of = 16'h07E0; // GREEN
            4'h2: color_of = 16'h001F; // BLUE
            4'h3: color_of = 16'hFFE0; // YELLOW
            4'h4: color_of = 16'hF81F; // MAGENTA
            4'h5: color_of = 16'h07FF; // CYAN
            4'h6: color_of = 16'hFD20; // ORANGE
            4'h7: color_of = 16'hAFE5; // LIGHT BLUE
            4'h8: color_of = 16'hC618; // PURPLE
            4'h9: color_of = 16'h0000; // BLACK
            4'hA: color_of = 16'h8410; // BROWN
            4'hB: color_of = 16'h39E7; // LIGHT GREEN
            4'hC: color_of = 16'hFFE5; // PALE YELLOW
            4'hD: color_of = 16'h79E0; // LIGHT CYAN
            4'hE: color_of = 16'hAFE0; // LIGHT MAGENTA
            4'hF: color_of = 16'h07E7; // LIGHT BLUE-GREEN
            default: color_of = 16'h0000; // BLACK
        endcase
    end
endfunction

// ===============================================================
//                CLEAR & SIGNAL SYNCHRONIZATION
// ===============================================================
// UI state IDs (match menu_fsm)
localparam UI_FILES  = 3'd2;
localparam UI_CANVAS = 3'd3;
localparam UI_COLOR  = 3'd4;

reg [2:0] ui_prev = 3'd0;
always @(posedge clk) ui_prev <= ui_state;

wire enter_canvas_from_files = (ui_prev == UI_FILES) && (ui_state == UI_CANVAS);
wire enter_canvas_fast       = 1'b0;

reg [19:0] clear_cnt = 20'd0;
wire clear_level_clk = (clear_cnt != 0);
always @(posedge clk) begin
    if (enter_canvas_fast)
        clear_cnt <= 20'd1_000_000;
    else if (clear_cnt != 0)
        clear_cnt <= clear_cnt - 1'b1;
end

reg clear_sync1 = 1'b0, clear_sync2 = 1'b0;
always @(posedge clk6p25) begin
    clear_sync1 <= clear_level_clk;
    clear_sync2 <= clear_sync1;
end
wire clear_level_slow = clear_sync2;

reg click_cdc1 = 1'b0, click_cdc2 = 1'b0;
always @(posedge clk6p25) begin
    click_cdc1 <= cursor_click;
    click_cdc2 <= click_cdc1;
end
wire cursor_click_6m25 = click_cdc2;
reg upd_tgl_clk = 1'b0;
always @(posedge clk) begin
    if (cursor_update)
        upd_tgl_clk <= ~upd_tgl_clk;
end
reg [1:0] upd_sync = 2'b00;
always @(posedge clk6p25) begin
    upd_sync <= {upd_sync[0], upd_tgl_clk};
end
wire cursor_update_6m25 = (upd_sync[1] ^ upd_sync[0]);
reg [2:0] ui_cdc1 = 3'd0, ui_cdc2 = 3'd0;
always @(posedge clk6p25) begin
    ui_cdc1 <= ui_state;
    ui_cdc2 <= ui_cdc1;
end
wire in_canvas_6m25 = (ui_cdc2 == 3'd3);

reg [15:0] sw_cdc1 = 16'd0, sw_cdc2 = 16'd0;
always @(posedge clk6p25) begin
    sw_cdc1 <= sw;
    sw_cdc2 <= sw_cdc1;
end
wire lock_canvas_6m25 = sw_cdc2[15];
wire clear_canvas_sw_6m25 = sw_cdc2[14];

// ===============================================================
//              WELCOME animation (6.25 MHz)
// ===============================================================
reg       wel_phase_6m25 = 1'b0;
reg [6:0] wel_sweep_6m25 = 7'd20;  
reg [2:0] ui_prev_6m25   = 3'd0;
reg [1:0] wel_slow3 = 2'd0;

wire in_welcome_6m25    = (ui_cdc2 == 3'd1);
wire enter_welcome_6m25 = (ui_prev_6m25 != 3'd1) && in_welcome_6m25;
wire welcome_done_6m25  = wel_phase_6m25;

always @(posedge clk6p25) begin
    ui_prev_6m25 <= ui_cdc2;
end

wire fb_l, sep_l, sap_l;
always @(posedge clk6p25) begin
    if (enter_welcome_6m25) begin
        wel_phase_6m25 <= 1'b0;
        wel_sweep_6m25 <= 7'd20;   
        wel_slow3      <= 2'd0;
    end else if (fb_l) begin
        if (wel_phase_6m25 == 1'b0) begin
            if (wel_sweep_6m25 < 7'd75) begin
                if (wel_slow3 == 2'd2) begin
                    wel_sweep_6m25 <= wel_sweep_6m25 + 7'd2; 
                    wel_slow3      <= 2'd0;
                end else begin
                    wel_slow3 <= wel_slow3 + 2'd1;
                end
            end else begin
                wel_phase_6m25 <= 1'b1;
            end
        end
    end
end

reg wel_done_cdc1 = 1'b0, wel_done_cdc2 = 1'b0;
always @(posedge clk) begin
    wel_done_cdc1 <= welcome_done_6m25;
    wel_done_cdc2 <= wel_done_cdc1;
end
assign welcome_done_clk = wel_done_cdc2;

// ===============================================================
//           Brush size control (1..10) + CDC to 6.25 MHz
// ===============================================================
reg [3:0] brush_size_clk = 4'd1;
wire in_canvas_clk = (ui_state == 3'd3);
wire size_led_tool =
    (active_tool == 4'd1) || 
    (active_tool == 4'd2);   

always @(posedge clk) begin
    if (in_canvas_clk && size_led_tool) begin
        if (u_pulse) begin
            if (brush_size_clk < 4'd10)
                brush_size_clk <= brush_size_clk + 4'd1;
        end else if (d_pulse) begin
            if (brush_size_clk > 4'd1)
                brush_size_clk <= brush_size_clk - 4'd1;
        end
    end
end

reg [3:0] brush_cdc1 = 4'd1, brush_cdc2 = 4'd1;
always @(posedge clk6p25) begin
    brush_cdc1 <= brush_size_clk;
    brush_cdc2 <= brush_cdc1;
end
wire [3:0] brush_size_6m25 = brush_cdc2;
wire led_enable_clk = in_canvas_clk && size_led_tool;
reg  led_en_cdc1 = 1'b0, led_en_cdc2 = 1'b0;
always @(posedge clk6p25) begin
    led_en_cdc1 <= led_enable_clk;
    led_en_cdc2 <= led_en_cdc1;
end
wire led_en_6m25 = led_en_cdc2;

// ===============================================================
//                PER-TOOL COLOR SELECTION (clk domain)
// ===============================================================
reg [15:0] pen_color_clk  = 16'h0000; // black
reg [15:0] line_color_clk = 16'h0000; // red
reg [15:0] rect_color_clk = 16'h0000; // green
reg [15:0] circ_color_clk = 16'h0000; // blue

always @(posedge clk) begin
    if (color_pick_valid) begin
        case (active_tool)
            4'd1: pen_color_clk  <= color_pick_value; // pen
            4'd3: line_color_clk <= color_pick_value; // line
            4'd5: rect_color_clk <= color_pick_value; // rect
            4'd6: circ_color_clk <= color_pick_value; // circ
            default: pen_color_clk <= color_pick_value; // fallback
        endcase
    end
end

// CDC to 6.25 MHz
reg [15:0] pen_cdc1,  pen_cdc2;
reg [15:0] line_cdc1, line_cdc2;
reg [15:0] rect_cdc1, rect_cdc2;
reg [15:0] circ_cdc1, circ_cdc2;
always @(posedge clk6p25) begin
    pen_cdc1  <= pen_color_clk;   pen_cdc2  <= pen_cdc1;
    line_cdc1 <= line_color_clk;  line_cdc2 <= line_cdc1;
    rect_cdc1 <= rect_color_clk;  rect_cdc2 <= rect_cdc1;
    circ_cdc1 <= circ_color_clk;  circ_cdc2 <= circ_cdc1;
end
wire [15:0] pen_color_6m25  = pen_cdc2;
wire [15:0] line_color_6m25 = line_cdc2;
wire [15:0] rect_color_6m25 = rect_cdc2;
wire [15:0] circ_color_6m25 = circ_cdc2;

// ===============================================================
//                         LEFT OLED (JA)
// ===============================================================
wire [12:0] pix_idx_l;
reg  [15:0] pix_dat_l;

wire [6:0] x_raw_l = pix_idx_l % 96;
wire [6:0] y_raw_l = pix_idx_l / 96;
wire [6:0] x_l = 7'd95 - x_raw_l;  // rotated 180
wire [6:0] y_l = 7'd63 - y_raw_l;

localparam RGB_BLACK = 16'h0000;
localparam RGB_WHITE = 16'hFFFF;
localparam RGB_BG    = 16'h7DFF;
localparam RGB_BOX   = 16'hC618;
localparam RGB_HIL   = 16'hFFFF;
localparam RGB_FRAME = 16'hFFE0;
localparam RGB_DK    = 16'h2104;
localparam RGB_GRN   = 16'h07E0;

function in_rect;
    input [6:0] x, y;
    input [6:0] x0, y0, x1, y1;
    begin
        in_rect = (x>=x0 && x<=x1 && y>=y0 && y<=y1);
    end
endfunction
function is_border;
    input [6:0] x, y;
    input [6:0] x0, y0, x1, y1;
    begin
        is_border = ((x>=x0 && x<=x1 && (y==y0 || y==y1)) ||
                     (y>=y0 && y<=y1 && (x==x0 || x==x1)));
    end
endfunction

wire [2:0] ui_l = (ui_cdc2==3'd0) ? 3'd1 : ui_cdc2;
// FILES grid
wire files_outer = (x_l>=7'd6  && x_l<=7'd89 && (y_l==7'd6 || y_l==7'd57)) ||
                   (y_l>=7'd6  && y_l<=7'd57 && (x_l==7'd6 || x_l==7'd89));
wire files_vsplit = (y_l>=7'd6 && y_l<=7'd57) && (x_l==7'd47 || x_l==7'd48);
wire files_hsplit = (x_l>=7'd6 && x_l<=7'd89) && (y_l==7'd31 || y_l==7'd32);

// --- Preview box definitions ---
localparam [6:0] P_X0=6,  P_Y0=6,  P_X1=46,  P_Y1=30; // Slot 0
localparam [6:0] P_X2=49, P_Y2=6,  P_X3=89, P_Y3=30; // Slot 1
localparam [6:0] P_X4=6,  P_Y4=33, P_X5=46, P_Y5=57; // Slot 2
localparam [6:0] P_X6=49, P_Y6=33, P_X7=89, P_Y7=57; // Slot 3
localparam [6:0] P_W = 41; // 46-6+1
localparam [6:0] P_H = 25; // 30-6+1

// MENU geometry (back + 4x2), matches menu_fsm hitboxes
localparam [6:0] BK_X0 = 7'd1,  BK_Y0 = 7'd1,  BK_X1 = 7'd9, BK_Y1 = 7'd9;  // unchanged back
wire bd_back_box = is_border(x_l, y_l, BK_X0, BK_Y0, BK_X1, BK_Y1);

localparam [6:0] Xg0 = 7'd14;
localparam [6:0] Yg0 = 7'd4;
localparam [6:0] TW  = 7'd16;    // width
localparam [6:0] TH  = 7'd24;    // height
localparam [6:0] SX  = 7'd4;
localparam [6:0] SY  = 7'd6;

localparam [6:0] TX0 = Xg0;
localparam [6:0] TX1 = Xg0 + (TW + SX);
localparam [6:0] TX2 = Xg0 + (TW + SX)*2;
localparam [6:0] TX3 = Xg0 + (TW + SX)*3;
localparam [6:0] TY0 = Yg0;
localparam [6:0] TY1 = Yg0 + (TH + SY);

wire bd_t0 = is_border(x_l,y_l, TX0,TY0, TX0+TW-1, TY0+TH-1);
wire bd_t1 = is_border(x_l,y_l, TX1,TY0, TX1+TW-1, TY0+TH-1);
wire bd_t2 = is_border(x_l,y_l, TX2,TY0, TX2+TW-1, TY0+TH-1);
wire bd_t3 = is_border(x_l,y_l, TX3,TY0, TX3+TW-1, TY0+TH-1);
wire bd_t4 = is_border(x_l,y_l, TX0,TY1, TX0+TW-1, TY1+TH-1);
wire bd_t5 = is_border(x_l,y_l, TX1,TY1, TX1+TW-1, TY1+TH-1);
wire bd_t6 = is_border(x_l,y_l, TX2,TY1, TX2+TW-1, TY1+TH-1);
wire bd_t7 = is_border(x_l,y_l, TX3,TY1, TX3+TW-1, TY1+TH-1);

wire in_t0 = in_rect(x_l,y_l, TX0,TY0, TX0+TW-1, TY0+TH-1);
wire in_t1 = in_rect(x_l,y_l, TX1,TY0, TX1+TW-1, TY0+TH-1);
wire in_t2 = in_rect(x_l,y_l, TX2,TY0, TX2+TW-1, TY0+TH-1);
wire in_t3 = in_rect(x_l,y_l, TX3,TY0, TX3+TW-1, TY0+TH-1);
wire in_t4 = in_rect(x_l,y_l, TX0,TY1, TX0+TW-1, TY1+TH-1);
wire in_t5 = in_rect(x_l,y_l, TX1,TY1, TX1+TW-1, TY1+TH-1);
wire in_t6 = in_rect(x_l,y_l, TX2,TY1, TX2+TW-1, TY1+TH-1);
wire in_t7 = in_rect(x_l,y_l, TX3,TY1, TX3+TW-1, TY1+TH-1);

wire pen_active    = (ui_state==3'd3) && (active_tool==4'd1);
wire eraser_active = (ui_state==3'd3) && (active_tool==4'd2);
wire line_active   = (ui_state==3'd3) && (active_tool==4'd3);
wire rect_active   = (ui_state==3'd3) && (active_tool==4'd5);
wire circ_active   = (ui_state==3'd3) && (active_tool==4'd6);
wire fill_active   = (ui_state==3'd3) && (active_tool==4'd4);

wire signed [7:0] dxl = $signed({1'b0,x_l}) - $signed({1'b0,cursor_x});
wire signed [7:0] dyl = $signed({1'b0,y_l}) - $signed({1'b0,cursor_y});
wire [15:0] d2_l = dxl*dxl + dyl*dyl;

localparam signed [8:0] AR_S_L = 9'sd15; 
wire in_big_tri_l = (((3 * dxl - dyl) >= 8'sd0) && ((3 * dyl - dxl) >= 8'sd0)) && ((dxl + dyl) <= AR_S_L); // Big triangle
wire in_small_tri_l = (((3 * dxl - dyl) >= 8'sd3) && ((3 * dyl - dxl) >= 8'sd3)) && ((dxl + dyl) <= (AR_S_L - 9'sd2)); // Small inner triangle
wire in_cut_tri_l = (dxl - 8'sd2 >= 8'sd3) && (dyl >= 8'sd5) && (((dxl - 8'sd2) + (dyl - 8'sd5)) <= 9'sd6); // Cut-out portion at the base
wire cut_edge_l = (dxl - 8'sd2 >= 8'sd4) && (dyl >= 8'sd6) && (((dxl - 8'sd2) + (dyl - 8'sd5)) <= 9'sd8); // Edge for the notch

wire arrow_fill_l = in_small_tri_l && ~in_cut_tri_l;
wire arrow_edge_l = (in_big_tri_l && ~arrow_fill_l && ~cut_edge_l);

localparam integer CUR_Ro2 = 9;
localparam integer CUR_Ri2 = 4;

function glyph5x7;
    input [7:0] ch;
    input [2:0] gx;
    input [2:0] gy;
    reg   [4:0] row;
    begin
        row = 5'b00000;
        case (ch)
            "E": case (gy) 
                3'd0: row=5'b11111; 3'd1: row=5'b10000; 3'd2: row=5'b11100;
                3'd3: row=5'b10000; 3'd4: row=5'b10000; 3'd5: row=5'b11111;
                default: row=5'b00000; endcase
            "M": case (gy) 
                3'd0: row=5'b10001; 3'd1: row=5'b11011; 3'd2: row=5'b10101;
                3'd3: row=5'b10101; 3'd4: row=5'b10001; 3'd5: row=5'b10001;
                default: row=5'b00000; endcase
            "P": case (gy)
                3'd0: row=5'b11110; 3'd1: row=5'b10001; 3'd2: row=5'b11110;
                3'd3: row=5'b10000; 3'd4: row=5'b10000; 3'd5: row=5'b10000; 
                default: row=5'b00000; endcase
            "T": case (gy)
                3'd0: row=5'b11111; 3'd1: row=5'b00100; 3'd2: row=5'b00100;
                3'd3: row=5'b00100; 3'd4: row=5'b00100; 3'd5: row=5'b00100; 
                default: row=5'b00000; endcase
            "Y": case (gy) 
                3'd0: row=5'b10001; 3'd1: row=5'b10001; 3'd2: row=5'b01010;
                3'd3: row=5'b00100; 3'd4: row=5'b00100; 3'd5: row=5'b00100;
                default: row=5'b00000; endcase
            "W": case (gy)
                3'd0: row=5'b10001; 3'd1: row=5'b10001; 3'd2: row=5'b10101;
                3'd3: row=5'b10101; 3'd4: row=5'b10101; 3'd5: row=5'b11011;
                3'd6: row=5'b10001; default: row=5'b00000; endcase
            "a": case (gy)
                3'd1: row=5'b01110; 3'd2: row=5'b00001; 3'd3: row=5'b01111;
                3'd4: row=5'b10001; 3'd5: row=5'b01111; default: row=5'b00000; endcase
            "c": case (gy)
                3'd1: row=5'b01110; 3'd2: row=5'b10000; 3'd3: row=5'b10000;
                3'd4: row=5'b10000; 3'd5: row=5'b01110; default: row=5'b00000; endcase
            "e": case (gy)
                3'd1: row=5'b01110; 3'd2: row=5'b10001; 3'd3: row=5'b11111;
                3'd4: row=5'b10000; 3'd5: row=5'b01110; default: row=5'b00000; endcase
            "i": case (gy)
                3'd1: row=5'b00100; 3'd3: row=5'b00100; 3'd4: row=5'b00100;
                3'd5: row=5'b01110; default: row=5'b00000; endcase
            "l": case (gy)
                3'd0: row=5'b00100; 3'd1: row=5'b00100; 3'd2: row=5'b00100;
                3'd3: row=5'b00100; 3'd4: row=5'b00100; 3'd5: row=5'b00110;
                default: row=5'b00000; endcase
            "m": case (gy)
                3'd1: row=5'b11010; 3'd2: row=5'b10101; 3'd3: row=5'b10101;
                3'd4: row=5'b10101; 3'd5: row=5'b10101; default: row=5'b00000; endcase
            "n": case (gy)
                3'd1: row=5'b11110; 3'd2: row=5'b10001; 3'd3: row=5'b10001;
                3'd4: row=5'b10001; default: row=5'b00000; endcase
            "o": case (gy)
                3'd1: row=5'b01110; 3'd2: row=5'b10001; 3'd3: row=5'b10001;
                3'd4: row=5'b10001; 3'd5: row=5'b01110; default: row=5'b00000; endcase
            "t": case (gy)
                3'd0: row=5'b00100; 3'd1: row=5'b11111; 3'd2: row=5'b00100;
                3'd3: row=5'b00100; 3'd4: row=5'b00100; 3'd5: row=5'b00011;
                default: row=5'b00000; endcase
            " ": row = 5'b00000;
            ".": case (gy)
                3'd5: row=5'b00100; default: row=5'b00000; endcase
            default: row = 5'b00000;
        endcase
        glyph5x7 = row[4-gx];
    end
endfunction

function char_hit;
    input [6:0] x;
    input [6:0] y;
    input [6:0] sx;
    input [6:0] sy;
    input [7:0] ch;
    reg hit;
    begin
        hit = 1'b0;
        if ((x>=sx) && (x<sx+5) && (y>=sy) && (y<sy+7)) begin
            if (glyph5x7(ch, x-sx, y-sy))
                hit = 1'b1;
        end
        char_hit = hit;
    end
endfunction

function char_hit_scaled;
    input [6:0] x;
    input [6:0] y;
    input [6:0] sx;
    input [6:0] sy;
    input [7:0] ch;
    input [2:0] scale; 
    reg hit;
    reg [6:0] lx, ly;
    reg [6:0] w, h;
    reg [6:0] gx_s, gy_s;
    begin
        hit = 1'b0;
        w = 5*scale;
        h = 7*scale;
        if ((x>=sx) && (x<sx+w) && (y>=sy) && (y<sy+h)) begin
            lx = x - sx;
            ly = y - sy;
            gx_s = lx / scale; 
            gy_s = ly / scale;
            if (glyph5x7(ch, gx_s[2:0], gy_s[2:0]))
                hit = 1'b1;
        end
        char_hit_scaled = hit;
    end
endfunction

// Rainbow color for "Paint.io" letters (P,a,i,n,t,.,i,o)
function [15:0] paintio_color;
    input [2:0] idx; // 0..7
    begin
        case (idx)
            3'd0: paintio_color = 16'hF800; // red
            3'd1: paintio_color = 16'hFD20; // orange
            3'd2: paintio_color = 16'hFFE0; // yellow
            3'd3: paintio_color = 16'h07E0; // green
            3'd4: paintio_color = 16'h07FF; // cyan
            3'd5: paintio_color = 16'h001F; // blue
            3'd6: paintio_color = 16'hF81F; // magenta
            3'd7: paintio_color = 16'hAFE5; // pink-ish
            default: paintio_color = 16'hFFFF;
        endcase
    end
endfunction

// ===================== COLOR PAGE GEOMETRY =====================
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

// ---------- ICON DRAWING HELPERS  ----------
localparam integer ICON_W = 10;
localparam integer ICON_H = 14;
function [3:0] icon_bit;
    input [2:0] tool;
    input [3:0] gx;
    input [3:0] gy;
    reg [3:0] bitv;  
    integer dx, dy, r2;
    begin
        bitv = 4'b0000;  
        case (tool)
            3'd0: begin
                if ((gy == (gx-1) && gx >= 2 && gx <= 6 && gy >= 1 && gy <= 5) || 
                (gy == (gx+1) && gx >= 1 && gx <= 5 && gy >= 2 && gy <= 6) || 
                (gy == gx && gx >= 2 && gx <= 6 && gy >= 2 && gy <= 6) || 
                (gy == (gx+2) && gx >= 1 && gx <= 5 && gy >= 3 && gy <= 7) || 
                (gy == (gx-2) && gx >= 3 && gx <= 7 && gy >= 1 && gy <= 5))
                    bitv = 4'd3; 

                if ((gy == 1 && gx == 2) || (gy == 2 && gx == 1) || (gy == 1 && gx == 1)) 
                    bitv = 4'd9;  

                if ((gy == (gx-1) && gx >= 7 && gx <= 9 && gy >= 6 && gy <= 8) || 
                (gy == (gx+1) && gx >= 6 && gx <= 8 && gy >= 7 && gy <= 9) || 
                (gy == gx && gx >= 7 && gx <= 9 && gy >= 7 && gy <= 9) || 
                (gy == (gx+2) && gx >= 6 && gx <= 8 && gy >= 8 && gy <= 10) || 
                (gy == (gx-2) && gx >= 8 && gx <= 10 && gy >= 6 && gy <= 8)) 
                    bitv = 4'd4;  
            end
            3'd1: begin
                if ( (gx==1 || gx==ICON_W-2) && (gy>=1 && gy<=ICON_H-2) ) bitv = 4'd9;
                if ( (gy==1 || gy==4 || gy==ICON_H-2) && (gx>=1 && gx<=ICON_W-2) ) bitv = 4'd9;
                if ( (gy>=5 && gy<=ICON_H-3) && (gx>=2 && gx<=ICON_W-3)) bitv = 4'd4;
            end
            3'd2: begin
                if ( ((gx==1) && (gy==4)) ||
                     ((gx==2 || gx==5 || gx==4) && (gy>=3 && gy<=5)) ||
                     ((gx==3) && (gy>=2 && gy<=6)) ||
                     ((gx==6) && (gy>=3 && gy<=9)) ||
                     ((gx==7) && (gy>=4 && gy<=9)) ||
                     ((gx==8) && (gy>=5 && gy<=9))) bitv = 4'd1;
            end
            3'd3: begin
               if ( ((gx==9) && (gy==4)) ||
                     ((gx==8 || gx==5 || gx==6) && (gy>=3 && gy<=5)) ||
                     ((gx==7) && (gy>=2 && gy<=6)) ||
                     ((gx==4) && (gy>=3 && gy<=9)) ||
                     ((gx==3) && (gy>=4 && gy<=9)) ||
                     ((gx==2) && (gy>=5 && gy<=9))) bitv = 4'd1;
            end
            3'd4: begin
                if ((gx == gy) && (gx<ICON_W) && (gy<ICON_H)) bitv = 4'd1;
                if ((gx==gy) && (gx>=4 && gx<=6)) bitv = 4'd1;
            end
            3'd5: begin
                if ( (gx==1 || gx==ICON_W-2) && (gy>=2 && gy<=ICON_H-3) ) bitv = 4'd1;
                if ( (gy==2 || gy==ICON_H-3) && (gx>=1 && gx<=ICON_W-2) ) bitv = 4'd1;
            end
            3'd6: begin
                dx = $signed({1'b0,gx}) - 4;
                dy = $signed({1'b0,gy}) - 7;
                r2 = dx*dx + dy*dy;
                if (r2 <= 16) bitv = 4'd1;
                if (r2 <= 9)  bitv = 4'd0; 
            end
            3'd7: begin
                if ((gx>=0 && gx<=4) && (gy>=0 && gy<=6)) bitv = 4'd0;
                if ((gx>=0 && gx<=4) && (gy>=7 && gy<=14)) bitv = 4'd1;
                if ((gx>=5 && gx<=9) && (gy>=0 && gy<=6)) bitv = 4'd2;
                if ((gx>=5 && gx<=9) && (gy>=7 && gy<=14)) bitv = 4'd3;
            end
            default: bitv = 4'b0000;
        endcase
        icon_bit = bitv;
    end
endfunction


function [6:0] icon_origin_x;
    input [6:0] tile_x;
    begin
        icon_origin_x = tile_x + ((TW - ICON_W) >> 1);
    end
endfunction
function [6:0] icon_origin_y;
    input [6:0] tile_y;
    begin
        icon_origin_y = tile_y + ((TH - ICON_H) >> 1);
    end
endfunction
localparam [6:0] WEL_X0   = 7'd14;
localparam [6:0] WEL_Y0   = 7'd14;  
localparam [6:0] WEL_STEP = 7'd7;  

// ******** Combinational logic for preview scaling ********
reg [6:0] x_rel_calc; 
reg [6:0] y_rel_calc; 

always @(*) begin
    x_rel_calc = 7'd0;
    y_rel_calc = 7'd0;
    
    if (in_rect(x_l, y_l, P_X0, P_Y0, P_X1, P_Y1)) begin 
        x_rel_calc = x_l - P_X0;
        y_rel_calc = y_l - P_Y0;
    end else if (in_rect(x_l, y_l, P_X2, P_Y2, P_X3, P_Y3)) begin 
        x_rel_calc = x_l - P_X2;
        y_rel_calc = y_l - P_Y2;
    end else if (in_rect(x_l, y_l, P_X4, P_Y4, P_X5, P_Y5)) begin 
        x_rel_calc = x_l - P_X4;
        y_rel_calc = y_l - P_Y4;
    end else if (in_rect(x_l, y_l, P_X6, P_Y6, P_X7, P_Y7)) begin 
        x_rel_calc = x_l - P_X6;
        y_rel_calc = y_l - P_Y6;
    end
end

wire [6:0] fb_x_prev = (x_rel_calc * 96) / P_W; 
wire [6:0] fb_y_prev = (y_rel_calc * 64) / P_H;

wire [12:0] fb_prev_addr = (fb_y_prev * 96) + fb_x_prev; 

function [15:0] empty_preview_pixel;
    input [6:0] x, y; 
    reg [15:0] color;
    begin
        color = RGB_WHITE; 
        if (char_hit(x, y, 6+0*6, 9, "E")) color = RGB_DK;
        else if (char_hit(x, y, 6+1*6, 9, "M")) color = RGB_DK;
        else if (char_hit(x, y, 6+2*6, 9, "P")) color = RGB_DK;
        else if (char_hit(x, y, 6+3*6, 9, "T")) color = RGB_DK;
        else if (char_hit(x, y, 6+4*6, 9, "Y")) color = RGB_DK;
        empty_preview_pixel = color;
    end
endfunction
wire [15:0] fb_prev_r0, fb_prev_r1, fb_prev_r2, fb_prev_r3;
reg [3:0] canvas_inited = 4'b0000;
// LEFT OLED shader
always @(*) begin
    pix_dat_l = RGB_DK;

    case (ui_l)
        // -------- WELCOME --------
        3'd1: begin
            pix_dat_l = RGB_DK;
            if (wel_phase_6m25 == 1'b0) begin
                if (in_rect(x_l, y_l, 7'd20, 7'd28, 7'd75, 7'd36) && (x_l <= wel_sweep_6m25))
                    pix_dat_l = RGB_GRN;
            end else begin
           if ( char_hit(x_l,y_l, WEL_X0 + WEL_STEP*0, WEL_Y0,   "W") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*0 + 7'd1, WEL_Y0,   "W")
             || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*0, WEL_Y0+1, "W") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*0 + 7'd1, WEL_Y0+1, "W") ) pix_dat_l = RGB_WHITE;
           else if ( char_hit(x_l,y_l, WEL_X0 + WEL_STEP*1, WEL_Y0,   "e") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*1 + 7'd1, WEL_Y0,   "e")
                  || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*1, WEL_Y0+1, "e") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*1 + 7'd1, WEL_Y0+1, "e") ) pix_dat_l = RGB_WHITE;
           else if ( char_hit(x_l,y_l, WEL_X0 + WEL_STEP*2, WEL_Y0,   "l") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*2 + 7'd1, WEL_Y0,   "l")
                  || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*2, WEL_Y0+1, "l") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*2 + 7'd1, WEL_Y0+1, "l") ) pix_dat_l = RGB_WHITE;
           else if ( char_hit(x_l,y_l, WEL_X0 + WEL_STEP*3, WEL_Y0,   "c") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*3 + 7'd1, WEL_Y0,   "c")
                  || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*3, WEL_Y0+1, "c") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*3 + 7'd1, WEL_Y0+1, "c") ) pix_dat_l = RGB_WHITE;
           else if ( char_hit(x_l,y_l, WEL_X0 + WEL_STEP*4, WEL_Y0,   "o") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*4 + 7'd1, WEL_Y0,   "o")
                  || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*4, WEL_Y0+1, "o") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*4 + 7'd1, WEL_Y0+1, "o") ) pix_dat_l = RGB_WHITE;
           else if ( char_hit(x_l,y_l, WEL_X0 + WEL_STEP*5, WEL_Y0,   "m") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*5 + 7'd1, WEL_Y0,   "m")
                  || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*5, WEL_Y0+1, "m") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*5 + 7'd1, WEL_Y0+1, "m") ) pix_dat_l = RGB_WHITE;
           else if ( char_hit(x_l,y_l, WEL_X0 + WEL_STEP*6, WEL_Y0,   "e") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*6 + 7'd1, WEL_Y0,   "e")
                  || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*6, WEL_Y0+1, "e") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*6 + 7'd1, WEL_Y0+1, "e") ) pix_dat_l = RGB_WHITE;
            
           else if ( char_hit(x_l,y_l, WEL_X0 + WEL_STEP*8, WEL_Y0,   "T") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*8 + 7'd1, WEL_Y0,   "T")
                  || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*8, WEL_Y0+1, "T") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*8 + 7'd1, WEL_Y0+1, "T") ) pix_dat_l = RGB_WHITE;
           else if ( char_hit(x_l,y_l, WEL_X0 + WEL_STEP*9, WEL_Y0,   "o") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*9 + 7'd1, WEL_Y0,   "o")
                  || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*9, WEL_Y0+1, "o") || char_hit(x_l,y_l, WEL_X0 + WEL_STEP*9 + 7'd1, WEL_Y0+1, "o") ) pix_dat_l = RGB_WHITE;
                
                else if (char_hit_scaled(x_l,y_l, 7'd8  + 7'd10*0, 7'd32, "P", 3'd2) ||
                         char_hit_scaled(x_l,y_l, 7'd9  + 7'd10*0, 7'd32, "P", 3'd2)) pix_dat_l = paintio_color(3'd0);
                else if (char_hit_scaled(x_l,y_l, 7'd8  + 7'd10*1, 7'd32, "a", 3'd2) ||
                         char_hit_scaled(x_l,y_l, 7'd9  + 7'd10*1, 7'd32, "a", 3'd2)) pix_dat_l = paintio_color(3'd1);
                else if (char_hit_scaled(x_l,y_l, 7'd8  + 7'd10*2, 7'd32, "i", 3'd2) ||
                         char_hit_scaled(x_l,y_l, 7'd9  + 7'd10*2, 7'd32, "i", 3'd2)) pix_dat_l = paintio_color(3'd2);
                else if (char_hit_scaled(x_l,y_l, 7'd8  + 7'd10*3, 7'd32, "n", 3'd2) ||
                         char_hit_scaled(x_l,y_l, 7'd9  + 7'd10*3, 7'd32, "n", 3'd2)) pix_dat_l = paintio_color(3'd3);
                else if (char_hit_scaled(x_l,y_l, 7'd8  + 7'd10*4, 7'd32, "t", 3'd2) ||
                         char_hit_scaled(x_l,y_l, 7'd9  + 7'd10*4, 7'd32, "t", 3'd2)) pix_dat_l = paintio_color(3'd4);
                else if (char_hit_scaled(x_l,y_l, 7'd8  + 7'd10*5, 7'd32, ".", 3'd2) ||
                         char_hit_scaled(x_l,y_l, 7'd9  + 7'd10*5, 7'd32, ".", 3'd2)) pix_dat_l = paintio_color(3'd5);
                else if (char_hit_scaled(x_l,y_l, 7'd8  + 7'd10*6, 7'd32, "i", 3'd2) ||
                         char_hit_scaled(x_l,y_l, 7'd9  + 7'd10*6, 7'd32, "i", 3'd2)) pix_dat_l = paintio_color(3'd6);
                else if (char_hit_scaled(x_l,y_l, 7'd8  + 7'd10*7, 7'd32, "o", 3'd2) ||
                         char_hit_scaled(x_l,y_l, 7'd9  + 7'd10*7, 7'd32, "o", 3'd2)) pix_dat_l = paintio_color(3'd7);
            end
        end

        // -------- FILES --------
        3'd2: begin
            pix_dat_l = RGB_BLACK; 
            if (in_rect(x_l, y_l, P_X0, P_Y0, P_X1, P_Y1)) begin
                pix_dat_l = !canvas_inited[0] ? empty_preview_pixel(x_rel_calc, y_rel_calc) : fb_prev_r0;
            end else if (in_rect(x_l, y_l, P_X2, P_Y2, P_X3, P_Y3)) begin 
                pix_dat_l = !canvas_inited[1] ? empty_preview_pixel(x_rel_calc, y_rel_calc) : fb_prev_r1;
            end else if (in_rect(x_l, y_l, P_X4, P_Y4, P_X5, P_Y5)) begin 
                pix_dat_l = !canvas_inited[2] ? empty_preview_pixel(x_rel_calc, y_rel_calc) : fb_prev_r2;
            end else if (in_rect(x_l, y_l, P_X6, P_Y6, P_X7, P_Y7)) begin 
                pix_dat_l = !canvas_inited[3] ? empty_preview_pixel(x_rel_calc, y_rel_calc) : fb_prev_r3;
            end
            
            if (files_outer || files_vsplit || files_hsplit)
                pix_dat_l = RGB_FRAME;
        end

        // -------- CANVAS MENU --------
        3'd3: begin
            pix_dat_l = RGB_BG;

            if (in_t0||in_t1||in_t2||in_t3||in_t4||in_t5||in_t6||in_t7)
                pix_dat_l = RGB_BOX;

            if (pen_active   && in_t0) pix_dat_l = RGB_HIL;
            if (eraser_active&& in_t1) pix_dat_l = RGB_HIL;
            if (line_active  && in_t4) pix_dat_l = RGB_HIL;
            if (rect_active  && in_t5) pix_dat_l = RGB_HIL;
            if (circ_active  && in_t6) pix_dat_l = RGB_HIL;
            if (fill_active  && in_t7) pix_dat_l = RGB_HIL;

            if (in_rect(x_l,y_l, BK_X0+2, BK_Y0+3, BK_X0+2, BK_Y0+9)) pix_dat_l = RGB_BLACK;
            if (in_rect(x_l,y_l, BK_X0+3, BK_Y0+4, BK_X0+3, BK_Y0+8)) pix_dat_l = RGB_BLACK;
            if (in_rect(x_l,y_l, BK_X0+4, BK_Y0+5, BK_X0+4, BK_Y0+7)) pix_dat_l = RGB_BLACK;

            if (in_t0) begin
                if ( (x_l >= icon_origin_x(TX0)) && (x_l < icon_origin_x(TX0) + ICON_W) &&
                     (y_l >= icon_origin_y(TY0)) && (y_l < icon_origin_y(TY0) + ICON_H) ) begin
                    if (icon_bit(3'd0, x_l - icon_origin_x(TX0), y_l - icon_origin_y(TY0)) != 4'd0)
                        pix_dat_l = color_of(icon_bit(3'd0, x_l - icon_origin_x(TX0), y_l - icon_origin_y(TY0)));
                end
            end
            if (in_t1) begin
                if ( (x_l >= icon_origin_x(TX1)) && (x_l < icon_origin_x(TX1) + ICON_W) &&
                     (y_l >= icon_origin_y(TY0)) && (y_l < icon_origin_y(TY0) + ICON_H) ) begin
                    if (icon_bit(3'd1, x_l - icon_origin_x(TX1), y_l - icon_origin_y(TY0)) != 4'd0)
                        pix_dat_l = color_of(icon_bit(3'd1, x_l - icon_origin_x(TX1), y_l - icon_origin_y(TY0)));
                end
            end
            if (in_t2) begin
                if ( (x_l >= icon_origin_x(TX2)) && (x_l < icon_origin_x(TX2) + ICON_W) &&
                     (y_l >= icon_origin_y(TY0)) && (y_l < icon_origin_y(TY0) + ICON_H) ) begin
                    if ( icon_bit(3'd2, x_l - icon_origin_x(TX2), y_l - icon_origin_y(TY0)) )
                        pix_dat_l = RGB_BLACK;
                end
            end
            if (in_t3) begin
                if ( (x_l >= icon_origin_x(TX3)) && (x_l < icon_origin_x(TX3) + ICON_W) &&
                     (y_l >= icon_origin_y(TY0)) && (y_l < icon_origin_y(TY0) + ICON_H) ) begin
                    if ( icon_bit(3'd3, x_l - icon_origin_x(TX3), y_l - icon_origin_y(TY0)) )
                        pix_dat_l = RGB_BLACK;
                end
            end
            if (in_t4) begin
                if ( (x_l >= icon_origin_x(TX0)) && (x_l < icon_origin_x(TX0) + ICON_W) &&
                     (y_l >= icon_origin_y(TY1)) && (y_l < icon_origin_y(TY1) + ICON_H) ) begin
                    if ( icon_bit(3'd4, x_l - icon_origin_x(TX0), y_l - icon_origin_y(TY1)) )
                        pix_dat_l = RGB_BLACK;
                end
            end
            if (in_t5) begin
                if ( (x_l >= icon_origin_x(TX1)) && (x_l < icon_origin_x(TX1) + ICON_W) &&
                     (y_l >= icon_origin_y(TY1)) && (y_l < icon_origin_y(TY1) + ICON_H) ) begin
                    if ( icon_bit(3'd5, x_l - icon_origin_x(TX1), y_l - icon_origin_y(TY1)) )
                        pix_dat_l = RGB_BLACK;
                end
            end
            if (in_t6) begin
                if ( (x_l >= icon_origin_x(TX2)) && (x_l < icon_origin_x(TX2) + ICON_W) &&
                     (y_l >= icon_origin_y(TY1)) && (y_l < icon_origin_y(TY1) + ICON_H) ) begin
                    if ( icon_bit(3'd6, x_l - icon_origin_x(TX2), y_l - icon_origin_y(TY1)) )
                        pix_dat_l = RGB_BLACK;
                end
            end
            if (in_t7) begin
                if ((x_l >= icon_origin_x(TX3)) && (x_l < icon_origin_x(TX3) + ICON_W) &&
                    (y_l >= icon_origin_y(TY1)) && (y_l < icon_origin_y(TY1) + ICON_H) ) begin
                    pix_dat_l = color_of(icon_bit(3'd7, x_l - icon_origin_x(TX3), y_l - icon_origin_y(TY1)));
                end
            end

            if (bd_back_box || bd_t0 || bd_t1 || bd_t2 || bd_t3 || bd_t4 || bd_t5 || bd_t6 || bd_t7)
                pix_dat_l = RGB_BLACK;
        end

        // -------- COLOR PAGE (expanded tiles) --------
        3'd4: begin
            pix_dat_l = RGB_BG;

            if (in_rect(x_l,y_l, cp_x(2'd0), cp_y(2'd0), cp_x(2'd0)+CP_TW-1, cp_y(2'd0)+CP_TH-1)) pix_dat_l = color_of(4'd0);
            else if (in_rect(x_l,y_l, cp_x(2'd1), cp_y(2'd0), cp_x(2'd1)+CP_TW-1, cp_y(2'd0)+CP_TH-1)) pix_dat_l = color_of(4'd1);
            else if (in_rect(x_l,y_l, cp_x(2'd2), cp_y(2'd0), cp_x(2'd2)+CP_TW-1, cp_y(2'd0)+CP_TH-1)) pix_dat_l = color_of(4'd2);
            else if (in_rect(x_l,y_l, cp_x(2'd3), cp_y(2'd0), cp_x(2'd3)+CP_TW-1, cp_y(2'd0)+CP_TH-1)) pix_dat_l = color_of(4'd3);
            else if (in_rect(x_l,y_l, cp_x(2'd0), cp_y(2'd1), cp_x(2'd0)+CP_TW-1, cp_y(2'd1)+CP_TH-1)) pix_dat_l = color_of(4'd4);
            else if (in_rect(x_l,y_l, cp_x(2'd1), cp_y(2'd1), cp_x(2'd1)+CP_TW-1, cp_y(2'd1)+CP_TH-1)) pix_dat_l = color_of(4'd5);
            else if (in_rect(x_l,y_l, cp_x(2'd2), cp_y(2'd1), cp_x(2'd2)+CP_TW-1, cp_y(2'd1)+CP_TH-1)) pix_dat_l = color_of(4'd6);
            else if (in_rect(x_l,y_l, cp_x(2'd3), cp_y(2'd1), cp_x(2'd3)+CP_TW-1, cp_y(2'd1)+CP_TH-1)) pix_dat_l = color_of(4'd7);
            else if (in_rect(x_l,y_l, cp_x(2'd0), cp_y(2'd2), cp_x(2'd0)+CP_TW-1, cp_y(2'd2)+CP_TH-1)) pix_dat_l = color_of(4'd8);
            else if (in_rect(x_l,y_l, cp_x(2'd1), cp_y(2'd2), cp_x(2'd1)+CP_TW-1, cp_y(2'd2)+CP_TH-1)) pix_dat_l = color_of(4'd9);
            else if (in_rect(x_l,y_l, cp_x(2'd2), cp_y(2'd2), cp_x(2'd2)+CP_TW-1, cp_y(2'd2)+CP_TH-1)) pix_dat_l = color_of(4'd10);
            else if (in_rect(x_l,y_l, cp_x(2'd3), cp_y(2'd2), cp_x(2'd3)+CP_TW-1, cp_y(2'd2)+CP_TH-1)) pix_dat_l = color_of(4'd11);
            else if (in_rect(x_l,y_l, cp_x(2'd0), cp_y(2'd3), cp_x(2'd0)+CP_TW-1, cp_y(2'd3)+CP_TH-1)) pix_dat_l = color_of(4'd12);
            else if (in_rect(x_l,y_l, cp_x(2'd1), cp_y(2'd3), cp_x(2'd1)+CP_TW-1, cp_y(2'd3)+CP_TH-1)) pix_dat_l = color_of(4'd13);
            else if (in_rect(x_l,y_l, cp_x(2'd2), cp_y(2'd3), cp_x(2'd2)+CP_TW-1, cp_y(2'd3)+CP_TH-1)) pix_dat_l = color_of(4'd14);
            else if (in_rect(x_l,y_l, cp_x(2'd3), cp_y(2'd3), cp_x(2'd3)+CP_TW-1, cp_y(2'd3)+CP_TH-1)) pix_dat_l = color_of(4'd15);

            if (in_rect(x_l,y_l, BK_X0+2, BK_Y0+3, BK_X0+2, BK_Y0+9)) pix_dat_l = RGB_BLACK;
            if (in_rect(x_l,y_l, BK_X0+3, BK_Y0+4, BK_X0+3, BK_Y0+8)) pix_dat_l = RGB_BLACK;
            if (in_rect(x_l,y_l, BK_X0+4, BK_Y0+5, BK_X0+4, BK_Y0+7)) pix_dat_l = RGB_BLACK;

            if (bd_back_box) pix_dat_l = RGB_BLACK;
        end

        default: begin
            pix_dat_l = RGB_DK;
        end
    endcase

    // Cursor overlay on LEFT only when LEFT is active
    if (active_screen==1'b0) begin
        if (arrow_edge_l)      pix_dat_l = RGB_BLACK; 
        else if (arrow_fill_l) pix_dat_l = RGB_WHITE; 
    end
end

Oled_Display u_oled_left (
    .clk            (clk6p25),
    .reset          (1'b0),
    .frame_begin    (fb_l),
    .sending_pixels (sep_l),
    .sample_pixel   (sap_l),
    .pixel_index    (pix_idx_l),
    .pixel_data     (pix_dat_l),
    .cs             (JA[0]),
    .sdin           (JA[1]),
    .sclk           (JA[3]),
    .d_cn           (JA[4]),
    .resn           (JA[5]),
    .vccen          (JA[6]),
    .pmoden         (JA[7])
);
assign JA[2] = 1'b0;

// ===============================================================
//                RIGHT OLED (JB) + CANVAS FB + CURSOR
// ===============================================================
wire        fb_r, sep_r, sap_r;
wire [12:0] pix_idx_r;
reg  [15:0] pix_dat_r;

wire [6:0] x_r = pix_idx_r % 96;
wire [6:0] y_r = pix_idx_r / 96;

// Zoom mapping: display px -> framebuffer coords
wire [6:0] sx, sy;
zoom_mapper #(.FB_W(96), .FB_H(64)) u_zmap_disp (
    .px(x_r), .py(y_r),
    .zoom_shift(zoom_shift),
    .view_x(view_x), .view_y(view_y),
    .fx(sx), .fy(sy)
);

// Map cursor display coords to framebuffer for drawing
wire [6:0] draw_fx, draw_fy;
zoom_mapper #(.FB_W(96), .FB_H(64)) u_zmap_draw (
    .px(cursor_x), .py(cursor_y),
    .zoom_shift(zoom_shift),
    .view_x(view_x), .view_y(view_y),
    .fx(draw_fx), .fy(draw_fy)
);

// FB read/busy
wire [12:0] fb_rd_addr = (sy << 6) + (sy << 5) + sx; 
wire [15:0] fb_color_r;
wire        fb_busy;
reg [1:0] file_cdc1 = 2'd0, file_cdc2 = 2'd0;
always @(posedge clk6p25) begin
    file_cdc1 <= file_sel;
    file_cdc2 <= file_cdc1;
end
wire [1:0] file_sel_6m25 = file_cdc2;

reg [1:0] file_sel_q_6m25 = 2'd0;
always @(posedge clk6p25) file_sel_q_6m25 <= file_sel_6m25;
wire canvas_switch_pulse = (file_sel_6m25 != file_sel_q_6m25);

// Tool selects 
wire use_brush = in_canvas_6m25 && ((active_tool == 4'd1) || (active_tool == 4'd2));
wire use_line  = in_canvas_6m25 && (active_tool == 4'd3);
wire use_rect  = in_canvas_6m25 && (active_tool == 4'd5);
wire use_circ  = in_canvas_6m25 && (active_tool == 4'd6);

// Brush path
wire [15:0] brush_color = (active_tool == 4'd2) ? 16'hFFFF : pen_color_6m25; // eraser=white
wire        brush_en    = cursor_click_6m25 && (active_screen==1'b1) && in_canvas_6m25 && ~clear_level_slow;

// Line
wire        line_en;
wire [6:0]  line_x, line_y;
wire [15:0] line_color;
wire        line_busy;

line_drawer #(.W(96), .H(64)) u_line (
    .clk        (clk6p25),
    .reset      (1'b0),
    .enable     (in_canvas_6m25 && (active_screen==1'b1) && ~clear_level_slow),
    .tool_active(use_line),
    .click      (cursor_click_6m25),
    .cur_x      (draw_fx),
    .cur_y      (draw_fy),
    .fb_busy    (fb_busy),
    .color_in   (line_color_6m25),
    .draw_x     (line_x),
    .draw_y     (line_y),
    .draw_color (line_color),
    .draw_en    (line_en),
    .busy       (line_busy)
);

// Rectangle
wire        rect_en;
wire [6:0]  rect_x, rect_y;
wire [15:0] rect_color;
wire        rect_busy;

rectangle_drawer #(.W(96), .H(64)) u_rect (
    .clk        (clk6p25),
    .reset      (1'b0),
    .enable     (in_canvas_6m25 && (active_screen==1'b1) && ~clear_level_slow),
    .tool_active(use_rect),
    .click      (cursor_click_6m25),
    .cur_x      (draw_fx),
    .cur_y      (draw_fy),
    .fb_busy    (fb_busy),
    .color_in   (rect_color_6m25),
    .draw_x     (rect_x),
    .draw_y     (rect_y),
    .draw_color (rect_color),
    .draw_en    (rect_en),
    .busy       (rect_busy)
);

// Circle
wire        circ_en;
wire [6:0]  circ_x, circ_y;
wire [15:0] circ_color;
wire        circ_busy;

circle_drawer #(.W(96), .H(64)) u_circ (
    .clk        (clk6p25),
    .reset      (1'b0),
    .enable     (in_canvas_6m25 && (active_screen==1'b1) && ~clear_level_slow),
    .tool_active(use_circ),
    .click      (cursor_click_6m25),
    .cur_x      (draw_fx),
    .cur_y      (draw_fy),
    .fb_busy    (fb_busy),
    .color_in   (circ_color_6m25),
    .draw_x     (circ_x),
    .draw_y     (circ_y),
    .draw_color (circ_color),
    .draw_en    (circ_en),
    .busy       (circ_busy)
);

// Final per-tool write selection
reg         fb_we;
reg [6:0]   fb_x;
reg [6:0]   fb_y;
reg [15:0]  fb_color;
  wire        ur_draw_en;
  wire [6:0]  ur_draw_x;
  wire [6:0]  ur_draw_y;
  wire [15:0] ur_draw_color;
  wire [3:0]  ur_brush_size;
  wire        ur_replay_clear;
  wire        ur_replay_active;

always @(*) begin
    fb_we    = 1'b0;
    fb_x     = 7'd0;
    fb_y     = 7'd0;
    fb_color = 16'h0000;

     // Priority to undo/redo replay
       if (ur_replay_active && ur_draw_en) begin
           fb_we    = 1'b1 && ~lock_canvas_6m25; 
           fb_x     = ur_draw_x;
           fb_y     = ur_draw_y;
           fb_color = ur_draw_color;
       end else if (use_line) begin
           fb_we    = line_en && ~lock_canvas_6m25; 
           fb_x     = line_x;
           fb_y     = line_y;
           fb_color = line_color;
       end else if (use_rect) begin
           fb_we    = rect_en && ~lock_canvas_6m25; 
           fb_x     = rect_x;
           fb_y     = rect_y;
           fb_color = rect_color;
       end else if (use_circ) begin
           fb_we    = circ_en && ~lock_canvas_6m25; 
           fb_x     = circ_x;
           fb_y     = circ_y;
           fb_color = circ_color;
       end else if (use_brush) begin
           fb_we    = (brush_en & ~fb_busy) && ~lock_canvas_6m25; 
           fb_x     = draw_fx;
           fb_y     = draw_fy;
           fb_color = brush_color;
       end
end

wire [3:0] brush_size_mux = use_brush ? brush_size_6m25 : 4'd1;
    reg         shape_evt_en;
    reg [6:0]   shape_evt_x;
    reg [6:0]   shape_evt_y;
    reg [15:0]  shape_evt_color;
    always @(*) begin
        shape_evt_en    = 1'b0;
        shape_evt_x     = 7'd0;
        shape_evt_y     = 7'd0;
        shape_evt_color = 16'h0000;
        if (use_line) begin
            shape_evt_en    = line_en;
            shape_evt_x     = line_x;
            shape_evt_y     = line_y;
            shape_evt_color = line_color;
        end else if (use_rect) begin
            shape_evt_en    = rect_en;
            shape_evt_x     = rect_x;
            shape_evt_y     = rect_y;
            shape_evt_color = rect_color;
        end else if (use_circ) begin
            shape_evt_en    = circ_en;
            shape_evt_x     = circ_x;
            shape_evt_y     = circ_y;
            shape_evt_color = circ_color;
        end
    end

    reg brush_click_q = 1'b0;
    always @(posedge clk6p25) begin
        brush_click_q <= (use_brush && cursor_click_6m25);
    end
    wire brush_op_start = (use_brush && cursor_click_6m25) && ~brush_click_q;
    wire brush_op_end   = ~(use_brush && cursor_click_6m25) && brush_click_q;
    reg line_busy_q = 1'b0, rect_busy_q = 1'b0, circ_busy_q = 1'b0;
    always @(posedge clk6p25) begin
        line_busy_q <= line_busy;
        rect_busy_q <= rect_busy;
        circ_busy_q <= circ_busy;
    end
    wire shape_op_start = (~line_busy_q & line_busy) | (~rect_busy_q & rect_busy) | (~circ_busy_q & circ_busy);
    wire shape_op_end   = (line_busy_q & ~line_busy) | (rect_busy_q & ~rect_busy) | (circ_busy_q & ~circ_busy);

    reg undo_tgl_clk = 1'b0, redo_tgl_clk = 1'b0;
    always @(posedge clk) begin
        if (cmd_undo) undo_tgl_clk <= ~undo_tgl_clk;
        if (cmd_redo) redo_tgl_clk <= ~redo_tgl_clk;
    end
    reg [1:0] undo_sync = 2'b00, redo_sync = 2'b00;
    always @(posedge clk6p25) begin
        undo_sync <= {undo_sync[0], undo_tgl_clk};
        redo_sync <= {redo_sync[0], redo_tgl_clk};
    end
    wire undo_pulse_6m25 = (undo_sync[1] ^ undo_sync[0]);
    wire redo_pulse_6m25 = (redo_sync[1] ^ redo_sync[0]);
    wire any_external_clear = clear_canvas_sw_6m25 || canvas_switch_pulse;
    reg clear_q_6m25 = 1'b0;
    always @(posedge clk6p25) clear_q_6m25 <= any_external_clear;
    wire undo_hist_reset = (~clear_q_6m25) & any_external_clear;

    undo_redo #(.OP_MAX(16), .EVT_MAX(256)) u_undo (
        .clk            (clk6p25),
        .reset          (undo_hist_reset), 
        .fb_busy        (fb_busy),
        .cap_enable     (in_canvas_6m25 && (active_screen==1'b1) && ~clear_level_slow),
        .brush_evt_en   (use_brush ? (cursor_click_6m25 && cursor_update_6m25) : 1'b0),
        .brush_x        (draw_fx),
        .brush_y        (draw_fy),
        .brush_color    (brush_color),
        .brush_size     (brush_size_6m25),
        .brush_op_start (brush_op_start),
        .brush_op_end   (brush_op_end),
        .shape_evt_en   (shape_evt_en),
        .shape_x        (shape_evt_x),
        .shape_y        (shape_evt_y),
        .shape_color    (shape_evt_color),
        .shape_op_start (shape_op_start),
        .shape_op_end   (shape_op_end),
        .undo_pulse     (undo_pulse_6m25),
        .redo_pulse     (redo_pulse_6m25),
        .out_draw_en    (ur_draw_en),
        .out_draw_x     (ur_draw_x),
        .out_draw_y     (ur_draw_y),
        .out_draw_color (ur_draw_color),
        .out_brush_size (ur_brush_size),
        .replay_clear   (ur_replay_clear),
        .replay_active  (ur_replay_active)
    );


wire [9:0] led_mux;
wire [9:0] led_bank0, led_bank1, led_bank2, led_bank3;
wire [15:0] fb_color_r0, fb_color_r1, fb_color_r2, fb_color_r3;
wire        fb_busy0, fb_busy1, fb_busy2, fb_busy3;

reg init_clear0 = 1'b0, init_clear1 = 1'b0, init_clear2 = 1'b0, init_clear3 = 1'b0;

always @(posedge clk6p25) begin
    init_clear0 <= 1'b0;
    init_clear1 <= 1'b0;
    init_clear2 <= 1'b0;
    init_clear3 <= 1'b0;
    if (!lock_canvas_6m25) begin
        case (file_sel_6m25)
            2'd0: if (!canvas_inited[0]) begin
                    init_clear0 <= 1'b1;
                    canvas_inited[0] <= 1'b1;
                end
            2'd1: if (!canvas_inited[1]) begin
                    init_clear1 <= 1'b1;
                    canvas_inited[1] <= 1'b1;
                end
            2'd2: if (!canvas_inited[2]) begin
                    init_clear2 <= 1'b1;
                    canvas_inited[2] <= 1'b1;
                end
            2'd3: if (!canvas_inited[3]) begin
                    init_clear3 <= 1'b1;
                    canvas_inited[3] <= 1'b1;
                end
            default: ;
        endcase
    end
end

wire do_clear = (~lock_canvas_6m25) && (ur_replay_clear || clear_canvas_sw_6m25);
wire we0 = fb_we && (file_sel_6m25 == 2'd0);
wire we1 = fb_we && (file_sel_6m25 == 2'd1);
wire we2 = fb_we && (file_sel_6m25 == 2'd2);
wire we3 = fb_we && (file_sel_6m25 == 2'd3);
wire clr0 = ((do_clear && (file_sel_6m25 == 2'd0)) || init_clear0);
wire clr1 = ((do_clear && (file_sel_6m25 == 2'd1)) || init_clear1);
wire clr2 = ((do_clear && (file_sel_6m25 == 2'd2)) || init_clear2);
wire clr3 = ((do_clear && (file_sel_6m25 == 2'd3)) || init_clear3);

canvas_fb #(.W(96), .H(64)) u_canvas0 (
    .clk        (clk6p25),
    .draw_x     (fb_x),
    .draw_y     (fb_y),
    .draw_color (fb_color),
    .draw_en    (we0),
    .brush_size (brush_size_mux),
    .led_en     (led_en_6m25 && (file_sel_6m25==2'd0)),
    .led        (led_bank0),
    .rd_addr    (fb_rd_addr),  
    .rd_data    (fb_color_r0),
    .rd_addr_b  (fb_prev_addr),
    .rd_data_b  (fb_prev_r0),
    .clear      (clr0),
    .clear_color(16'hFFFF),
    .busy       (fb_busy0)
);
canvas_fb #(.W(96), .H(64)) u_canvas1 (
    .clk        (clk6p25),
    .draw_x     (fb_x),
    .draw_y     (fb_y),
    .draw_color (fb_color),
    .draw_en    (we1),
    .brush_size (brush_size_mux),
    .led_en     (led_en_6m25 && (file_sel_6m25==2'd1)),
    .led        (led_bank1),
    .rd_addr    (fb_rd_addr),   
    .rd_data    (fb_color_r1),
    .rd_addr_b  (fb_prev_addr), 
    .rd_data_b  (fb_prev_r1),
    .clear      (clr1),
    .clear_color(16'hFFFF),
    .busy       (fb_busy1)
);
canvas_fb #(.W(96), .H(64)) u_canvas2 (
    .clk        (clk6p25),
    .draw_x     (fb_x),
    .draw_y     (fb_y),
    .draw_color (fb_color),
    .draw_en    (we2),
    .brush_size (brush_size_mux),
    .led_en     (led_en_6m25 && (file_sel_6m25==2'd2)),
    .led        (led_bank2),
    .rd_addr    (fb_rd_addr), 
    .rd_data    (fb_color_r2),
    .rd_addr_b  (fb_prev_addr), 
    .rd_data_b  (fb_prev_r2),
    .clear      (clr2),
    .clear_color(16'hFFFF),
    .busy       (fb_busy2)
);
canvas_fb #(.W(96), .H(64)) u_canvas3 (
    .clk        (clk6p25),
    .draw_x     (fb_x),
    .draw_y     (fb_y),
    .draw_color (fb_color),
    .draw_en    (we3),
    .brush_size (brush_size_mux),
    .led_en     (led_en_6m25 && (file_sel_6m25==2'd3)),
    .led        (led_bank3),
    .rd_addr    (fb_rd_addr),  
    .rd_data    (fb_color_r3),
    .rd_addr_b  (fb_prev_addr),
    .rd_data_b  (fb_prev_r3),
    .clear      (clr3),
    .clear_color(16'hFFFF),
    .busy       (fb_busy3)
);

assign fb_color_r = (file_sel_6m25==2'd0) ? fb_color_r0 :
                    (file_sel_6m25==2'd1) ? fb_color_r1 :
                    (file_sel_6m25==2'd2) ? fb_color_r2 : fb_color_r3;
assign fb_busy    = (file_sel_6m25==2'd0) ? fb_busy0 :
                    (file_sel_6m25==2'd1) ? fb_busy1 :
                    (file_sel_6m25==2'd2) ? fb_busy2 : fb_busy3;
assign led_mux    = (file_sel_6m25==2'd0) ? led_bank0 :
                    (file_sel_6m25==2'd1) ? led_bank1 :
                    (file_sel_6m25==2'd2) ? led_bank2 : led_bank3;
assign led [9:0] = led_mux;
assign led [13:10] = 0;
wire signed [7:0] dxr = $signed({1'b0,x_r}) - $signed({1'b0,cursor_x});
wire signed [7:0] dyr = $signed({1'b0,y_r}) - $signed({1'b0,cursor_y});
wire [15:0] d2_r = dxr*dxr + dyr*dyr;
localparam signed [8:0] AR_S_R = 9'sd15; 
wire in_big_tri_r = (((3 * dxr - dyr) >= 8'sd0) && ((3 * dyr - dxr) >= 8'sd0)) && ((dxr + dyr) <= AR_S_R); 
wire in_small_tri_r = (((3 * dxr - dyr) >= 8'sd3) && ((3 * dyr - dxr) >= 8'sd3)) && ((dxr + dyr) <= (AR_S_R - 9'sd2)); 
wire in_cut_tri_r = (dxr - 8'sd2 >= 8'sd3) && (dyr >= 8'sd5) && (((dxr - 8'sd2) + (dyr - 8'sd5)) <= 9'sd6); 
wire cut_edge_r = (dxr - 8'sd2 >= 8'sd4) && (dyr >= 8'sd6) && (((dxr - 8'sd2) + (dyr - 8'sd5)) <= 9'sd8); 
wire arrow_fill_r = in_small_tri_r && ~in_cut_tri_r;
wire arrow_edge_r = (in_big_tri_r && ~arrow_fill_r && ~cut_edge_r);

wire pennib = (((dxr == 0) && (dyr == 0)) || ((dxr == 0) && (dyr == 1)) || ((dxr == 1) && (dyr == 0)));
wire pen = (((dyr ==(dxr-1) && dxr >= 2 && dxr <= 6 && dyr >= 1 && dyr <= 5) || 
            (dyr == (dxr+1) && dxr >= 1 && dxr <= 5 && dyr >= 2 && dyr <= 6) || 
            (dyr == dxr && dxr >= 1 && dxr <= 6 && dyr >= 1 && dyr <= 6) || 
            (dyr == (dxr+2) && dxr >= 0 && dxr <= 5 && dyr >= 2 && dyr <= 7) || 
            (dyr == (dxr-2) && dxr >= 2 && dxr <= 7 && dyr >= 0 && dyr <= 5)));
wire peneraser = (((dyr == (dxr-1) && dxr >= 7 && dxr <= 9 && dyr >= 6 && dyr <= 8) || 
                   (dyr == (dxr+1) && dxr >= 6 && dxr <= 8 && dyr >= 7 && dyr <= 9) || 
                   (dyr == dxr && dxr >= 7 && dxr <= 9 && dyr >= 7 && dyr <= 9) || 
                   (dyr == (dxr+2) && dxr >= 6 && dxr <= 8 && dyr >= 8 && dyr <= 10) || 
                   (dyr == (dxr-2) && dxr >= 8 && dxr <= 10 && dyr >= 6 && dyr <= 8)) );

wire eraserpurple = ((dyr>=4 && dyr<=10) && (dxr>=1 && dxr<=6));
wire eraserboundary = (((dxr==0 || dxr==7) && (dyr>=0 && dyr<=11)) || ((dyr==0 || dyr==3 || dyr==11) && (dxr>=0 && dxr<=7)) );
wire eraserwhite = ((dyr>=1 && dyr<=2) && (dxr>=1 && dxr<=6));
wire [1:0] box_x = sx / 24;
wire [1:0] box_y = sy / 16;
wire [3:0] box_id = {box_y, box_x};

always @(*) begin
    if (right_screen_white_6m25)
        pix_dat_r = fb_color_r;
    else
        pix_dat_r = color_of(box_id);
    if (active_screen==1'b1) begin
        if (pen_active) begin
            if (pennib)         pix_dat_r = color_of(9);
            else if (pen)       pix_dat_r = color_of(3);
            else if (peneraser) pix_dat_r = color_of(4);
        end
        else if (eraser_active) begin
            if (eraserpurple)    pix_dat_r = color_of(4);
            else if (eraserboundary) pix_dat_r = color_of(9);
            else if (eraserwhite)  pix_dat_r = 16'hFFFF;
        end
        else begin
            if (arrow_edge_r)    pix_dat_r = 16'h0000; 
            else if (arrow_fill_r) pix_dat_r = 16'hFFFF; 
        end
    end
end

Oled_Display u_oled_right (
    .clk            (clk6p25),
    .reset          (1'b0),
    .frame_begin    (fb_r),
    .sending_pixels (sep_r),
    .sample_pixel   (sap_r),
    .pixel_index    (pix_idx_r),
    .pixel_data     (pix_dat_r),
    .cs             (JB[0]),
    .sdin           (JB[1]),
    .sclk           (JB[3]),
    .d_cn           (JB[4]),
    .resn           (JB[5]),
    .vccen          (JB[6]),
    .pmoden         (JB[7])
);
assign JB[2] = 1'b0;

// ********** 7 - Seg Display *************
wire clk300hz;
clock_divider u_clk_div_100hz (
.clk_in      (clk),
.divisor_in  (166665),
.clk_out     (clk300hz)
);
reg [1:0] digit = 0;
always @ (posedge clk300hz)begin
    an <= 4'b1111;
    seg <= 8'b11111111;
    digit <= digit+1;
    if (pen_active) begin
    case (digit)
      2'd0: begin an <= 4'b0111; seg <= 8'b10001100; end
      2'd1: begin an <= 4'b1011; seg <= 8'b10000110; end
      2'd2: begin an <= 4'b1101; seg <= 8'b10101011; end
      2'd3: begin an <= 4'b1110; seg <= 8'b11111111; end
    endcase
    end
    else if (eraser_active) begin
    case (digit)
      2'd0: begin an <= 4'b0111; seg <= 8'b10000110; end
      2'd1: begin an <= 4'b1011; seg <= 8'b10101111; end
      2'd2: begin an <= 4'b1101; seg <= 8'b10001000; end
      2'd3: begin an <= 4'b1110; seg <= 8'b10010010; end
    endcase
    end
    else if (line_active) begin
    case (digit)
      2'd0: begin an <= 4'b0111; seg <= 8'b11000111; end
      2'd1: begin an <= 4'b1011; seg <= 8'b11111001; end
      2'd2: begin an <= 4'b1101; seg <= 8'b10101011; end
      2'd3: begin an <= 4'b1110; seg <= 8'b10000110; end
    endcase
    end
    else if (rect_active) begin
    case (digit)
      2'd0: begin an <= 4'b0111; seg <= 8'b10101111; end
      2'd1: begin an <= 4'b1011; seg <= 8'b10000110; end
      2'd2: begin an <= 4'b1101; seg <= 8'b10100111; end
      2'd3: begin an <= 4'b1110; seg <= 8'b10000111; end
    endcase
    end
    else if (circ_active) begin
    case (digit)
      2'd0: begin an <= 4'b0111; seg <= 8'b10100111; end
      2'd1: begin an <= 4'b1011; seg <= 8'b11111011; end
      2'd2: begin an <= 4'b1101; seg <= 8'b10101111; end
      2'd3: begin an <= 4'b1110; seg <= 8'b10100111; end
    endcase
    end
    else begin
    case (digit)
      2'd0: begin an <= 4'b0111; seg <= 8'b10010010; end
      2'd1: begin an <= 4'b1011; seg <= 8'b00110000; end
      2'd2: begin an <= 4'b1101; seg <= 8'b11000000; end
      2'd3: begin an <= 4'b1110; seg <= 8'b10011001; end
    endcase
    end
end

endmodule