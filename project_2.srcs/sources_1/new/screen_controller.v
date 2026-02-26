`timescale 1ns / 1ps
module screen_controller(
    input  wire clk,
    input  wire reset,
    input  wire btnL_pulse,
    input  wire btnR_pulse,
    input  wire frame_sync,      
    output reg  active_screen,   
    output wire left_screen_en,
    output wire right_screen_en
);
    wire switch_allowed = frame_sync;
    initial active_screen = 1'b0; 

    always @(posedge clk or posedge reset) begin
        if (reset)
            active_screen <= 1'b0;
        else if (switch_allowed) begin
            if (btnR_pulse)
                active_screen <= 1'b1; 
            else if (btnL_pulse)
                active_screen <= 1'b0;
        end
    end

    assign left_screen_en  = (active_screen == 1'b0);
    assign right_screen_en = (active_screen == 1'b1);
endmodule
