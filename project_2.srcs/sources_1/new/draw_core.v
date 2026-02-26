`timescale 1ns / 1ps
// Verilog-2001 draw_core: gap-free strokes + circular brush
module draw_core #(
    parameter integer W        = 96,
    parameter integer H        = 64,
    parameter integer BRUSH_R  = 2          // brush radius in pixels
)(
    input  wire        clk,                  // same clock as canvas_fb (e.g., 6.25 MHz)
    input  wire        reset,
    input  wire        enable,               // only draw when true (ui_state==CANVAS && right active)
    input  wire        cursor_update,        // 1-cycle pulse per new PS/2 packet (sampled at clk)
    input  wire        cursor_click,         // level: left button held
    input  wire [6:0]  cur_fx,               // cursor mapped to FB coords
    input  wire [6:0]  cur_fy,
    input  wire [15:0] pen_color,            // already muxed for eraser (white) by top module

    output reg  [6:0]  wr_x,
    output reg  [6:0]  wr_y,
    output reg  [15:0] wr_color,
    output reg         wr_en,
    output reg         busy
);
    // ----------------------------
    // Parameters / constants
    // ----------------------------
    localparam integer R   = BRUSH_R;
    localparam integer R2  = BRUSH_R*BRUSH_R;

    // ----------------------------
    // Previous point tracking
    // ----------------------------
    reg        prev_valid;
    reg [6:0]  prev_fx;
    reg [6:0]  prev_fy;

    // ----------------------------
    // Bresenham state (use 32-bit signed integers for math safety)
    // ----------------------------
    reg  [6:0] x0_r, y0_r;      // current point on the line (as regs for easy casting)
    reg  [6:0] x1_r, y1_r;      // target point
    integer    dx_i, dy_i;      // dx >=0, dy <=0 convention (classic Bresenham uses dy negative)
    integer    sx_i, sy_i;      // step +1 or -1
    integer    err_i;           // error accumulator
    integer    e2_i;            // temp (2*err)

    // ----------------------------
    // Brush stamping iterators
    // ----------------------------
    integer ox_i, oy_i;         // sweep offsets within the circular brush
    integer px_i, py_i;         // candidate pixel position (signed for bounds checks)
    reg     stamp_active;       // high while we are sweeping the brush for the current (x0_r,y0_r)

    // ----------------------------
    // FSM
    // ----------------------------
    localparam [2:0] S_IDLE  = 3'd0,
                     S_PREP  = 3'd1,
                     S_STAMP = 3'd2,
                     S_STEP  = 3'd3;
    reg [2:0] state;

    // ----------------------------
    // Helpers (inline checks, no functions)
    // ----------------------------
    reg in_bounds;   // combinational flag

    // ----------------------------
    // Sequential control
    // ----------------------------
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            prev_valid   <= 1'b0;
            prev_fx      <= 7'd0;
            prev_fy      <= 7'd0;

            x0_r <= 7'd0; y0_r <= 7'd0;
            x1_r <= 7'd0; y1_r <= 7'd0;
            dx_i <= 0;    dy_i <= 0;
            sx_i <= 0;    sy_i <= 0;
            err_i<= 0;    e2_i<= 0;

            ox_i <= 0; oy_i <= 0;
            px_i <= 0; py_i <= 0;

            stamp_active <= 1'b0;

            wr_x    <= 7'd0;
            wr_y    <= 7'd0;
            wr_color<= 16'h0000;
            wr_en   <= 1'b0;

            busy    <= 1'b0;
            state   <= S_IDLE;
        end else begin
            // Default outputs each cycle
            wr_en <= 1'b0;

            case (state)
                // ---------------------------------
                S_IDLE: begin
                    busy <= 1'b0;

                    // Reset prev_valid when button released so a new stroke starts a new line
                    if (!cursor_click)
                        prev_valid <= 1'b0;

                    // On a fresh mouse event while clicking and enabled: start a line or a dot
                    if (enable && cursor_click && cursor_update) begin
                        if (prev_valid) begin
                            // Prepare line from prev -> current
                            x0_r <= prev_fx;
                            y0_r <= prev_fy;
                            x1_r <= cur_fx;
                            y1_r <= cur_fy;

                            // Bresenham init (integer math)
                            // dx = abs(x1-x0), dy = -abs(y1-y0)
                            if (cur_fx >= prev_fx) dx_i <= cur_fx - prev_fx; else dx_i <= prev_fx - cur_fx;
                            if (cur_fy >= prev_fy) dy_i <= - (cur_fy - prev_fy); else dy_i <= - (prev_fy - cur_fy);

                            sx_i  <= (prev_fx < cur_fx) ? 1 : -1;
                            sy_i  <= (prev_fy < cur_fy) ? 1 : -1;
                            err_i <= ((cur_fx >= prev_fx) ? (cur_fx - prev_fx) : (prev_fx - cur_fx)) +
                                     ((cur_fy >= prev_fy) ? - (cur_fy - prev_fy) : - (prev_fy - cur_fy));

                            // Start brush sweep on the first point
                            ox_i <= -R;
                            oy_i <= -R;
                            stamp_active <= 1'b1;

                            busy  <= 1'b1;
                            state <= S_STAMP;
                        end else begin
                            // First point of a stroke: stamp a single dot at current
                            x0_r <= cur_fx;
                            y0_r <= cur_fy;

                            ox_i <= -R;
                            oy_i <= -R;
                            stamp_active <= 1'b1;

                            busy  <= 1'b1;
                            state <= S_STAMP;
                        end

                        // Remember current as previous for the next event
                        prev_valid <= 1'b1;
                        prev_fx    <= cur_fx;
                        prev_fy    <= cur_fy;
                    end
                end

                // ---------------------------------
                // Sweep circular brush around (x0_r,y0_r), 1 pixel write per clock
                S_STAMP: begin
                    busy <= 1'b1;

                    // Default: compute candidate pixel for current offset
                    px_i = $signed({1'b0,x0_r}) + ox_i;
                    py_i = $signed({1'b0,y0_r}) + oy_i;

                    // bounds check (0..W-1, 0..H-1)
                    in_bounds = (px_i >= 0) && (px_i < W) && (py_i >= 0) && (py_i < H);

                    // inside circle?
                    if ( (ox_i*ox_i + oy_i*oy_i) <= R2 ) begin
                        if (in_bounds) begin
                            wr_x     <= px_i[6:0];
                            wr_y     <= py_i[6:0];
                            wr_color <= pen_color;
                            wr_en    <= 1'b1;       // write exactly one pixel this cycle
                        end
                    end

                    // advance brush offsets (nested loops, one pixel per clock)
                    if (ox_i < R) begin
                        ox_i <= ox_i + 1;
                    end else begin
                        ox_i <= -R;
                        if (oy_i < R) begin
                            oy_i <= oy_i + 1;
                        end else begin
                            // finished stamping this point
                            stamp_active <= 1'b0;
                            state <= S_STEP;
                        end
                    end
                end

                // ---------------------------------
                // Advance Bresenham one step (or finish)
                S_STEP: begin
                    busy <= 1'b1;

                    if ((x0_r == x1_r) && (y0_r == y1_r)) begin
                        // Done with the whole line
                        state <= S_IDLE;
                        busy  <= 1'b0;
                    end else begin
                        // One Bresenham step
                        e2_i = (err_i <<< 1);       // 2*err
                        if (e2_i >= dy_i) begin
                            err_i <= err_i + dy_i;
                            // x0_r += sx
                            if (sx_i > 0) x0_r <= x0_r + 1; else x0_r <= x0_r - 1;
                        end
                        if (e2_i <= dx_i) begin
                            err_i <= err_i + dx_i;
                            // y0_r += sy
                            if (sy_i > 0) y0_r <= y0_r + 1; else y0_r <= y0_r - 1;
                        end

                        // Stamp next point
                        ox_i <= -R;
                        oy_i <= -R;
                        stamp_active <= 1'b1;
                        state <= S_STAMP;
                    end
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

endmodule
