`timescale 1ns / 1ps
module cursor_controller(
    input  wire clk,
    input  wire reset,
    input  wire [11:0] xpos_raw,     // from MouseCtl
    input  wire [11:0] ypos_raw,     // from MouseCtl
    input  wire mouse_left,          // from MouseCtl
    input  wire new_event,           // 1-cycle pulse when new mouse packet ready
    input  wire active_screen,       // 0 = left (canvas), 1 = right (menu)
    output reg  [6:0] cursor_x,      // 0-95 valid range
    output reg  [6:0] cursor_y,      // 0-63 valid range
    output reg        cursor_click,  // high while left held
    output reg        cursor_update  // pulse on each new_event
);

    localparam MAX_X = 7'd95;
    localparam MAX_Y = 7'd63;

    reg prev_screen;
    reg [11:0] scaled_x = 0, scaled_y = 0;

    initial begin
        cursor_x = 7'd48; 
        cursor_y = 7'd32;
        prev_screen = 0;
        cursor_click = 0;
        cursor_update = 0;
    end

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            cursor_x <= 7'd48;
            cursor_y <= 7'd32;
            prev_screen <= 0;
            cursor_click <= 0;
            cursor_update <= 0;

        end else begin
            cursor_click <= mouse_left;
            cursor_update <= 0; 

            if (active_screen != prev_screen) begin
                prev_screen <= active_screen;
                cursor_x <= 7'd48;
                cursor_y <= 7'd32;
            end

            if (new_event) begin
                scaled_x = xpos_raw >> 3;
                scaled_y = ypos_raw >> 3;

                if (scaled_x[11:0] > MAX_X)begin
                    cursor_x <= MAX_X; 
                end            
                else
                    cursor_x <= scaled_x[6:0];

                if (scaled_y[11:0] > MAX_Y)begin
                    cursor_y <= MAX_Y;    
                end
                else
                    cursor_y <= scaled_y[6:0];

                cursor_update <= 1; 
            end
        end
    end
endmodule