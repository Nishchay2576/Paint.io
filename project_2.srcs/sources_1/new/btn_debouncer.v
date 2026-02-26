`timescale 1ns / 1ps
module btn_debouncer #(
    parameter integer CLK_FREQ_HZ   = 100_000_000, 
    parameter integer DEBOUNCE_MS   = 10           
)(
    input  wire clk,
    input  wire rst_n,
    input  wire btn_in,       
    output reg  btn_state,    
    output reg  btn_pulse    
);
    localparam integer COUNT_MAX = (CLK_FREQ_HZ / 1000) * DEBOUNCE_MS;

    reg btn_sync_0, btn_sync_1;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            btn_sync_0 <= 1'b0;
            btn_sync_1 <= 1'b0;
        end else begin
            btn_sync_0 <= btn_in;
            btn_sync_1 <= btn_sync_0;
        end
    end

    reg [$clog2(COUNT_MAX):0] cnt;
    reg btn_filtered;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            cnt <= 0;
            btn_filtered <= 0;
        end else begin
            if (btn_sync_1 != btn_filtered) begin
                cnt <= cnt + 1;
                if (cnt >= COUNT_MAX) begin
                    btn_filtered <= btn_sync_1;
                    cnt <= 0;
                end
            end else begin
                cnt <= 0;
            end
        end
    end

    reg btn_filtered_d;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            btn_filtered_d <= 0;
            btn_state <= 0;
            btn_pulse <= 0;
        end else begin
            btn_filtered_d <= btn_filtered;
            btn_state <= btn_filtered;
            btn_pulse <= (~btn_filtered_d & btn_filtered); 
        end
    end

endmodule
