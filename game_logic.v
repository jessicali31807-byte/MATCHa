// Game logic for the tea-pouring game
// All amounts are rows of tea pixels
module game_logic (clock, resetn, score_press, easy_press, medium_press,
                   hard_press, cup_amount, overflowing, requested_frame,
                   difficulty, target_level, score_bcd, feedback,
                   round_reset, pour_enable, lives, game_over, show_target);

    // Player inputs and current liquid state
    input clock, resetn;       // resetn = synchronized SW[1]
    input score_press, easy_press, medium_press, hard_press; // one-clock pulses
    input [5:0] cup_amount;
    input overflowing;
    input [2:0] requested_frame;

    // Game state and control signals sent to the animation and display
    output reg [1:0] difficulty;  // 0 easy, 1 medium, 2 hard
    output reg [5:0] target_level;
    output [23:0] score_bcd;     // six decimal digits, four bits per digit
    output reg [1:0] feedback;   // 0 none, 1 success, 2 too low, 3 too high
    output reg round_reset;      // clears liquids, not the score
    output pour_enable;
    output reg [1:0] lives;      // hearts left: 3, 2, 1 (0 = game over)
    output reg game_over;        // 1 after the third miss, until SW1 restarts
    output show_target;          // 1 while the target line should be drawn

    // 250 million clocks at 50 MHz (5 seconds)
    parameter [27:0] FEEDBACK_CYCLES = 28'd250000000;
    reg [27:0] feedback_timer;

    // 100 million clocks at 50 MHz (2 seconds): how long hard mode shows the line
    parameter [26:0] LINE_SHOW_CYCLES = 27'd100000000;
    reg [26:0] line_timer;

    localparam EASY = 2'd0, MEDIUM = 2'd1, HARD = 2'd2;

    // Track whether the current game has been initialized
    reg game_started;
    reg pour_ready; // require upright position after each round
    reg [19:0] score_tens_bcd; // All scores are multiples of 10
    assign score_bcd = {score_tens_bcd, 4'd0}; // Append a 0 to units digit to produce 6-digit score

    // Allow pouring only during an initialized game after the sensor returns upright
    assign pour_enable = resetn && game_started && pour_ready && !round_reset && !game_over;

    // Easy and medium always show the line; hard shows it only until line_timer runs out
    assign show_target = (difficulty != HARD) || (line_timer != 27'd0);

    // A linear feedback shift register (LFSR) generates pseudo-random values
    // On each clock edge, shift all bits left by one position
    // XOR bits 15, 13, 12 and 10 to calculate the new bit 0
    // Produces 65535 different nonzero states before repeating
    // Keep running even when SW1 is off so player timing selects the target
    reg [15:0] random_state = 16'hACE1;

    always @(posedge clock) begin
        random_state <= {random_state[14:0], random_state[15] ^
                         random_state[13] ^ random_state[12] ^ random_state[10]};
    end

    // Add 23 to obtain all 32 target levels from 23 to 54
    wire [5:0] random_candidate;
    assign random_candidate = 6'd23 + {1'b0, random_state[4:0]};

    // Choose the next target combinationally so it is ready when KEY0 is pressed
    reg [5:0] next_target;

    always @(*) begin
        next_target = random_candidate;

        // If the sampled target matches the current one, advance by one level
        if (game_started && next_target == target_level) begin
            if (next_target == 6'd54)
                next_target = 6'd23;
            else
                next_target = next_target + 6'd1;
        end
    end

    // Inclusive tolerance around the target (depending on difficulty level)
    // Select both the scoring window and the number of ten-point awards
    reg [5:0] tolerance;
    reg [1:0] ten_point_units;

    always @(*) begin
        case (difficulty)
            MEDIUM: begin
                tolerance = 6'd1;
                ten_point_units = 2'd2;
            end
            HARD: begin
                tolerance = 6'd2;
                ten_point_units = 2'd3;
            end

            default: begin
                tolerance = 6'd4;
                ten_point_units = 2'd1;
            end
        endcase
    end

    wire [5:0] lower_limit, upper_limit;
    assign lower_limit = target_level - tolerance;
    assign upper_limit = target_level + tolerance;

    // Add one decimal ten-point unit
    // Saturation avoids rolling the displayed score back to zero
    function [19:0] add_ten_points;
        input [19:0] previous_score;

        // Copy the existing digits before incrementing the least significant stored digit
        begin
            add_ten_points = previous_score;
            if (previous_score != 20'h99999) begin
                if (previous_score[3:0] != 4'd9)
                    add_ten_points[3:0] = previous_score[3:0] + 4'd1;

                // A digit of nine wraps to zero and carries into the next decimal digit
                else begin
                    add_ten_points[3:0] = 4'd0;
                    if (previous_score[7:4] != 4'd9)
                        add_ten_points[7:4] = previous_score[7:4] + 4'd1;
                    else begin
                        add_ten_points[7:4] = 4'd0;
                        if (previous_score[11:8] != 4'd9)
                            add_ten_points[11:8] = previous_score[11:8] + 4'd1;
                        else begin
                            add_ten_points[11:8] = 4'd0;
                            if (previous_score[15:12] != 4'd9)
                                add_ten_points[15:12] = previous_score[15:12] + 4'd1;
                            else begin
                                add_ten_points[15:12] = 4'd0;
                                add_ten_points[19:16] = previous_score[19:16] + 4'd1;
                            end
                        end
                    end
                end
            end
        end
    endfunction

    // Decode the difficulty buttons
    reg [1:0] selected_difficulty;
    wire difficulty_press;
    assign difficulty_press = easy_press || medium_press || hard_press;

    always @(*) begin
        selected_difficulty = difficulty;
        if (hard_press) selected_difficulty = HARD;
        else if (medium_press) selected_difficulty = MEDIUM;
        else if (easy_press) selected_difficulty = EASY;
    end

    // Game control: start, change difficulty, submit, or continue pouring
    always @(posedge clock or negedge resetn) begin

        // SW1 low clears the complete game and restores easy difficulty
        if (!resetn) begin
            game_started <= 1'b0;
            pour_ready <= 1'b0;
            difficulty <= EASY;
            target_level <= 6'd23;
            score_tens_bcd <= 20'd0;
            feedback <= 2'd0;
            feedback_timer <= 28'd0;
            round_reset <= 1'b0;
            lives <= 2'd3;
            game_over <= 1'b0;
            line_timer <= 27'd0;
        end
        else begin
            round_reset <= 1'b0;  // default: a round-reset pulse lasts one clock

            // Every new round (new target or difficulty change) shows the line again
            if (round_reset)
                line_timer <= LINE_SHOW_CYCLES;
            else if (line_timer != 27'd0)
                line_timer <= line_timer - 27'd1;

            if (feedback_timer != 28'd0) begin
                feedback_timer <= feedback_timer - 28'd1;
                if (feedback_timer == 28'd1)
                    feedback <= 2'd0;
            end

            // After the third miss, ignore every button until SW1 restarts the game
            if (game_over) begin
                // nothing: the failure screen stays up
            end

            // First clock after starting the game selects a target and initializes the round
            else if (!game_started) begin
                game_started <= 1'b1;
                target_level <= next_target;
                round_reset <= 1'b1;
                pour_ready <= 1'b0;
            end

            // Difficulty changes take priority over a simultaneous score press
            else if (difficulty_press) begin

                // Changing difficulty abandons the current attempt, retaining the score and target
                if (selected_difficulty != difficulty) begin
                    difficulty <= selected_difficulty;
                    feedback <= 2'd0;
                    feedback_timer <= 28'd0;
                    round_reset <= 1'b1;
                    pour_ready <= 1'b0;
                end
            end

            // KEY0 evaluates the current liquid level before the round reset
            else if (score_press && !round_reset) begin

                // A new submission replaces the old message and restarts its timer
                feedback_timer <= FEEDBACK_CYCLES;

                // Sample the current cup level; the animation clears it next clock
                // Check actual spilling and the upper boundary before checking the lower boundary
                // A miss (too high or too low) costs one heart; the third miss ends the game
                if (overflowing || cup_amount > upper_limit) begin
                    feedback <= 2'd3;
                    lives <= lives - 2'd1;
                    if (lives == 2'd1)
                        game_over <= 1'b1;
                end
                else if (cup_amount < lower_limit) begin
                    feedback <= 2'd2;
                    lives <= lives - 2'd1;
                    if (lives == 2'd1)
                        game_over <= 1'b1;
                end

                // The cup is within the inclusive tolerance
                else begin
                    feedback <= 2'd1;

                    // Apply the ten-point increment once, twice or three times depending on difficulty
                    case (ten_point_units)
                        2'd1: score_tens_bcd <= add_ten_points(score_tens_bcd);
                        2'd2: score_tens_bcd <= add_ten_points(add_ten_points(score_tens_bcd));
                        default: score_tens_bcd <= add_ten_points(add_ten_points(add_ten_points(score_tens_bcd)));
                    endcase
                end

                // Success or failure: new target and refill liquid
					 // Score stays unchanged on failure and is incremented only on success
                target_level <= next_target;
                round_reset <= 1'b1;
                pour_ready <= 1'b0;
            end

            // Start pouring only after the reset pulse ends and the requested frame is upright
            else if (!round_reset && requested_frame == 3'd0)
                pour_ready <= 1'b1; // prevent a held tilt from filling the next cup immediately
        end
    end

endmodule
