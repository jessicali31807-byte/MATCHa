// Synchronize and debounce all four active-low DE1-SoC push buttons
// Each physical press generates one clock-wide pulse, even if held down
module game_buttons (clock, resetn, KEY, press);
    input clock, resetn;
    input [3:0] KEY; // physical push buttons (active low)
    output [3:0] press; // processed button-press signals (active high)

    // Set the number of stable clock samples required before accepting a key transition
    parameter [18:0] DEBOUNCE_MAX = 19'd499999; // wait for 10 ms at 50 MHz

    wire [3:0] key_pulses;
    assign press = key_pulses;

    // Instantiate four independent debounce channels
    game_button key0_button (clock, resetn, KEY[0], key_pulses[0]);
    game_button key1_button (clock, resetn, KEY[1], key_pulses[1]);
    game_button key2_button (clock, resetn, KEY[2], key_pulses[2]);
    game_button key3_button (clock, resetn, KEY[3], key_pulses[3]);

    // Use the same debounce interval for every push button
    defparam key0_button.DEBOUNCE_MAX = DEBOUNCE_MAX;
    defparam key1_button.DEBOUNCE_MAX = DEBOUNCE_MAX;
    defparam key2_button.DEBOUNCE_MAX = DEBOUNCE_MAX;
    defparam key3_button.DEBOUNCE_MAX = DEBOUNCE_MAX;

endmodule

// Single-button synchronizer, debounce counter, and falling-edge detector
module game_button (clock, resetn, key_n, press);
    input clock, resetn, key_n;
    output reg press;
    parameter [18:0] DEBOUNCE_MAX = 19'd499999;
    reg key_sync_first, key_sync_second;             // two flip-flops reduce metastability risk

    // Store the last accepted stable button value
    reg debounced_key;

    // Count consecutive clock cycles for which the input differs from the accepted value
    reg [18:0] debounce_count;

    // Update the synchronizer and debounce state on the 50 MHz clock
    always @(posedge clock or negedge resetn) begin

        // Initialize active-low buttons as released and clear any pending press
        if (!resetn) begin
            key_sync_first <= 1'b1;  // assume button released
            key_sync_second <= 1'b1; // assume button released
            debounced_key <= 1'b1;
            debounce_count <= 19'd0;
            press <= 1'b0;
        end
        else begin

            // Pass the asynchronous physical button through two flip-flops to reduce risk of metastability
				// If button changes too close to a rising clock edge, it may violate a flip-flop's setup or hold time
            key_sync_first <= key_n;
            key_sync_second <= key_sync_first;

            // Default the press output low so an accepted press lasts exactly one clock
            press <= 1'b0;

            // If the input returns to the accepted value, discard the unstable transition
            if (key_sync_second == debounced_key)
                debounce_count <= 19'd0;

            // Accept the new value only after it remains different for the debounce duration
            else if (debounce_count == DEBOUNCE_MAX) begin
                debounced_key <= key_sync_second;
                debounce_count <= 19'd0;
                if (key_sync_second == 1'b0)
                    press <= 1'b1;  // only the falling edge is a press
            end

            // Continue counting while waiting for the new input to stabilize
            else
                debounce_count <= debounce_count + 1'b1;
        end
    end

endmodule
