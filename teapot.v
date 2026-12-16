module teapot (CLOCK_50, SW, KEY, LEDR, GPIO_0,
                    VGA_R, VGA_G, VGA_B, VGA_HS, VGA_VS,
                    VGA_BLANK_N, VGA_SYNC_N, VGA_CLK);

    input CLOCK_50;
    input [9:0] SW;
    input [3:0] KEY;
    output reg [9:0] LEDR;
    inout [35:0] GPIO_0;
    output [7:0] VGA_R, VGA_G, VGA_B;
    output VGA_HS, VGA_VS, VGA_BLANK_N, VGA_SYNC_N, VGA_CLK;

    // SW1 is reset for the entire game (active low)
    reg [1:0] start_switch_sync = 2'b00;

    // Two flip-flops synchronize the external switch with the clock
    always @(posedge CLOCK_50) begin
        start_switch_sync <= {start_switch_sync[0], SW[1]};
    end

    wire game_resetn;
    assign game_resetn = start_switch_sync[1];

    // KEY0 scores
	 // KEY1/2/3 choose easy/medium/hard
	 // All are active-low
    wire [3:0] key_press;
    game_buttons buttons (CLOCK_50, game_resetn, KEY, key_press);

    wire [7:0] tilt;
    wire [2:0] frame;
    wire [1:0] difficulty, feedback;
    wire [5:0] cup_amount, target_level;
    wire [23:0] score_bcd;
    wire round_reset, pour_enable, overflowing, pouring, cup_full;
    wire [1:0] lives;
    wire game_over, show_target;

    tilt_reader sensor (CLOCK_50, game_resetn, tilt, GPIO_0);

    // Map the sensor reading to an animation frame using the current difficulty
    game_tilt_to_frame tilt_mapper (tilt, difficulty, frame);
    defparam tilt_mapper.POUR_ON_NEGATIVE = 0; // 1 if direction reversed

    // Read the player actions and cup state, then produce score and round-control signals
    game_logic game_controller (CLOCK_50, game_resetn, key_press[0], key_press[1], key_press[2], key_press[3],
                      cup_amount, overflowing, frame, difficulty, target_level,
                      score_bcd, feedback, round_reset, pour_enable,
                      lives, game_over, show_target);

    wire [9:0] draw_x;
    wire [8:0] draw_y;
    wire [8:0] scene_color, draw_color;
    wire draw_write_enable;

    // Exposes the cup level/spill and accepts a round reset and pour enable
    teapot_animation_game animation (CLOCK_50, game_resetn, frame, draw_x, draw_y,
                                scene_color, draw_write_enable, pouring, cup_full,
                                round_reset, pour_enable, cup_amount, overflowing,
                                difficulty);

    // Display on-screen messages and text
	 // Overlay only changes pixel colors
    game_overlay overlay (draw_x, draw_y, scene_color, difficulty, target_level,
                      score_bcd, feedback, draw_color,
                      lives, game_over, show_target);

    vga_adapter screen (game_resetn, CLOCK_50, draw_color, draw_x, draw_y,
                        draw_write_enable, VGA_R, VGA_G, VGA_B, VGA_HS, VGA_VS,
                        VGA_BLANK_N, VGA_SYNC_N, VGA_CLK);

    defparam screen.RESOLUTION = "640x480";
    defparam screen.COLOR_DEPTH = 9;
    defparam screen.BACKGROUND_IMAGE = "black_640x480_9bit.mif";

    // LEDR are turned off when SW1 is off
    always @(*) begin
        LEDR = 10'b0;
        if (game_resetn) begin

            // Tilt indicator on LEDs 0 through 7
            LEDR[frame] = 1'b1;

            // Use the remaining LEDs to indicate a full cup and active pouring
            LEDR[8] = cup_full;
            LEDR[9] = pouring;
        end
    end

endmodule
