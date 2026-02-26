`timescale 1ns / 1ps
module undo_redo #(
    parameter integer OP_MAX  = 16,   
    parameter integer EVT_MAX = 256 
)(
    input  wire        clk,             
    input  wire        reset,
    input  wire        fb_busy,
    input  wire        cap_enable,
    input  wire        brush_evt_en,
    input  wire [6:0]  brush_x,
    input  wire [6:0]  brush_y,
    input  wire [15:0] brush_color,
    input  wire [3:0]  brush_size,
    input  wire        brush_op_start,
    input  wire        brush_op_end,
    input  wire        shape_evt_en,
    input  wire [6:0]  shape_x,
    input  wire [6:0]  shape_y,
    input  wire [15:0] shape_color,
    input  wire        shape_op_start,
    input  wire        shape_op_end,
    input  wire        undo_pulse,
    input  wire        redo_pulse,
    output reg         out_draw_en,
    output reg  [6:0]  out_draw_x,
    output reg  [6:0]  out_draw_y,
    output reg  [15:0] out_draw_color,
    output reg  [3:0]  out_brush_size,
    output reg         replay_clear,    
    output wire        replay_active
);
    localparam integer EVT_W = 35;

    reg [EVT_W-1:0] events   [0:OP_MAX*EVT_MAX-1];
    reg [8:0]       op_len   [0:OP_MAX-1]; 
    reg [$clog2(OP_MAX):0] total_ops;    
    reg [$clog2(OP_MAX):0] applied_ops;  
    reg [$clog2(OP_MAX)-1:0] cur_op_idx;  
    reg [8:0]               cur_evt_idx;  
    reg                     cap_open;     
    reg                     cap_is_brush; 

    localparam [1:0] R_IDLE=2'd0, R_CLEAR=2'd1, R_REPLAY=2'd2;
    reg [1:0] rstate;
    reg [$clog2(OP_MAX)-1:0] rp_op;      
    reg [8:0]               rp_ev;        
    reg [$clog2(OP_MAX):0]  target_ops;   
    reg                     clear_seen_busy;
    reg                     stamp_active;
    reg [6:0]               st_cx, st_cy;
    reg [15:0]              st_color;
    reg [3:0]               st_size;
    reg [3:0]               st_ix, st_iy; 
    reg signed [8:0]        st_half;
    reg signed [8:0]        st_base_x, st_base_y;
    reg signed [8:0]        st_px, st_py;

    assign replay_active = (rstate != R_IDLE);
    function integer idx_of;
        input integer opi;
        input integer evi;
        begin
            idx_of = (opi*EVT_MAX) + evi;
        end
    endfunction

    // Pack helpers
    function [EVT_W-1:0] pack_evt;
        input        is_brush;
        input [6:0]  x;
        input [6:0]  y;
        input [15:0] color;
        input [3:0]  size;
        begin
            pack_evt = {is_brush, x, y, color, size};
        end
    endfunction

    // Unpack helpers (combinational wires from current replay event)
    reg        _e_is_brush;
    reg [6:0]  _e_x;
    reg [6:0]  _e_y;
    reg [15:0] _e_color;
    reg [3:0]  _e_size;
    task unpack_evt;
        input [EVT_W-1:0] v;
        begin
            _e_is_brush = v[34];
            _e_x        = v[33:27];
            _e_y        = v[26:20];
            _e_color    = v[19:4];
            _e_size     = v[3:0];
        end
    endtask

    // Main sequential
    integer li;
    always @(posedge clk) begin
        if (reset) begin
            // init
            out_draw_en    <= 1'b0;
            out_draw_x     <= 7'd0;
            out_draw_y     <= 7'd0;
            out_draw_color <= 16'h0000;
            out_brush_size <= 4'd1;
            replay_clear   <= 1'b0;

            total_ops    <= 0;
            applied_ops  <= 0;
            cur_op_idx   <= 0;
            cur_evt_idx  <= 0;
            cap_open     <= 1'b0;
            cap_is_brush <= 1'b0;

            rstate          <= R_IDLE;
            rp_op           <= 0;
            rp_ev           <= 0;
            target_ops      <= 0;
            clear_seen_busy <= 1'b0;
            stamp_active    <= 1'b0;
            st_cx <= 7'd0; st_cy <= 7'd0; st_color <= 16'h0000; st_size <= 4'd1;
            st_ix <= 4'd0; st_iy <= 4'd0; st_half <= 9'sd0; st_base_x <= 9'sd0; st_base_y <= 9'sd0; st_px <= 9'sd0; st_py <= 9'sd0;
        end else begin
            // Default outputs
            out_draw_en  <= 1'b0;
            replay_clear <= 1'b0;

            if (rstate == R_IDLE) begin
                // ========== Live capture & pass-through ==========
                // Start of an operation
                if (!cap_open && cap_enable) begin
                    if (brush_op_start) begin
                        cap_open     <= 1'b1;
                        cap_is_brush <= 1'b1;
                        cur_evt_idx  <= 0;
                        // truncate redo tail if any
                        total_ops    <= applied_ops;
                        cur_op_idx   <= applied_ops[$clog2(OP_MAX)-1:0];
                    end else if (shape_op_start) begin
                        cap_open     <= 1'b1;
                        cap_is_brush <= 1'b0;
                        cur_evt_idx  <= 0;
                        total_ops    <= applied_ops;
                        cur_op_idx   <= applied_ops[$clog2(OP_MAX)-1:0];
                    end
                end

                // Event logging (and immediate output)
                if (cap_enable && (cap_open || brush_op_start || shape_op_start)) begin
                    if (cap_is_brush) begin
                        // Pass-through brush events
                        if (brush_evt_en && !fb_busy) begin
                            out_draw_en    <= 1'b1;
                            out_draw_x     <= brush_x;
                            out_draw_y     <= brush_y;
                            out_draw_color <= brush_color;
                            out_brush_size <= brush_size;

                            // log if within bounds
                            if (cur_op_idx < OP_MAX && cur_evt_idx < EVT_MAX) begin
                                events[idx_of(cur_op_idx, cur_evt_idx)] <= pack_evt(1'b1, brush_x, brush_y, brush_color, brush_size);
                                cur_evt_idx <= cur_evt_idx + 9'd1;
                            end
                        end
                        // Close op on end
                        if (brush_op_end) begin
                            if (cur_op_idx < OP_MAX) begin
                                op_len[cur_op_idx] <= (cur_evt_idx > EVT_MAX) ? EVT_MAX[8:0] : cur_evt_idx;
                                if (applied_ops < OP_MAX) begin
                                    applied_ops <= applied_ops + 1'b1;
                                    if ((applied_ops + 1'b1) > total_ops) total_ops <= applied_ops + 1'b1;
                                end
                            end
                            cap_open <= 1'b0;
                        end
                    end else begin
                        // Shape events (size=1)
                        if (shape_evt_en && !fb_busy) begin
                            out_draw_en    <= 1'b1;
                            out_draw_x     <= shape_x;
                            out_draw_y     <= shape_y;
                            out_draw_color <= shape_color;
                            out_brush_size <= 4'd1;

                            if (cur_op_idx < OP_MAX && cur_evt_idx < EVT_MAX) begin
                                events[idx_of(cur_op_idx, cur_evt_idx)] <= pack_evt(1'b0, shape_x, shape_y, shape_color, 4'd1);
                                cur_evt_idx <= cur_evt_idx + 9'd1;
                            end
                        end
                        if (shape_op_end) begin
                            if (cur_op_idx < OP_MAX) begin
                                op_len[cur_op_idx] <= (cur_evt_idx > EVT_MAX) ? EVT_MAX[8:0] : cur_evt_idx;
                                if (applied_ops < OP_MAX) begin
                                    applied_ops <= applied_ops + 1'b1;
                                    if ((applied_ops + 1'b1) > total_ops) total_ops <= applied_ops + 1'b1;
                                end
                            end
                            cap_open <= 1'b0;
                        end
                    end
                end

                // Undo/Redo requests
                if (!cap_open) begin
                    if (undo_pulse && (applied_ops > 0)) begin
                        target_ops      <= applied_ops - 1'b1;
                        rstate          <= R_CLEAR;
                        clear_seen_busy <= 1'b0;
                    end else if (redo_pulse && (applied_ops < total_ops)) begin
                        target_ops      <= applied_ops + 1'b1;
                        rstate          <= R_CLEAR;
                        clear_seen_busy <= 1'b0;
                    end
                end
            end else begin
                // ========== Replay state machine ==========
                case (rstate)
                    R_CLEAR: begin
                        // Request a clear and wait for busy to go high then low
                        replay_clear <= 1'b1;
                        if (fb_busy)
                            clear_seen_busy <= 1'b1;
                        else if (clear_seen_busy) begin
                            // move on once we observed busy deassert
                            rp_op <= 0;
                            rp_ev <= 0;
                            rstate <= R_REPLAY;
                        end
                    end
                    R_REPLAY: begin
                        if (rp_op < target_ops[$clog2(OP_MAX)-1:0]) begin
                            if (stamp_active) begin
                                if (!fb_busy) begin
                                    // emit one pixel of the expanded brush stamp
                                    st_px = st_base_x + $signed({5'd0, st_ix});
                                    st_py = st_base_y + $signed({5'd0, st_iy});
                                    out_draw_en    <= 1'b1;
                                    out_draw_x     <= st_px[6:0];
                                    out_draw_y     <= st_py[6:0];
                                    out_draw_color <= st_color;
                                    out_brush_size <= 4'd1; // expand to single-pixel writes

                                    if (st_ix + 4'd1 < st_size) begin
                                        st_ix <= st_ix + 4'd1;
                                    end else begin
                                        st_ix <= 4'd0;
                                        if (st_iy + 4'd1 < st_size) begin
                                            st_iy <= st_iy + 4'd1;
                                        end else begin
                                            // finished stamping this center
                                            stamp_active <= 1'b0;
                                            rp_ev <= rp_ev + 9'd1;
                                        end
                                    end
                                end
                            end else if (rp_ev < op_len[rp_op]) begin
                                // Fetch next event
                                unpack_evt(events[idx_of(rp_op, rp_ev)]);
                                if (_e_is_brush && (_e_size > 4'd1)) begin
                                    // start a stamp
                                    st_cx   <= _e_x;
                                    st_cy   <= _e_y;
                                    st_color<= _e_color;
                                    st_size <= _e_size;
                                    st_half <= $signed({5'd0, ((_e_size - 4'd1) >> 1)});
                                    st_base_x <= $signed({2'b00, _e_x}) - st_half;
                                    st_base_y <= $signed({2'b00, _e_y}) - st_half;
                                    st_ix   <= 4'd0;
                                    st_iy   <= 4'd0;
                                    stamp_active <= 1'b1;
                                end else if (!fb_busy) begin
                                    // single-pixel (shape or size==1 brush)
                                    out_draw_en    <= 1'b1;
                                    out_draw_x     <= _e_x;
                                    out_draw_y     <= _e_y;
                                    out_draw_color <= _e_color;
                                    out_brush_size <= 4'd1; // single pixel
                                    rp_ev          <= rp_ev + 9'd1;
                                end
                            end else begin
                                rp_op <= rp_op + 1'b1;
                                rp_ev <= 0;
                            end
                        end else begin
                            applied_ops <= target_ops;
                            rstate      <= R_IDLE;
                        end
                    end
                    default: rstate <= R_IDLE;
                endcase
            end
        end
    end
endmodule
