// difficulty-dependent version of tilt mapper
module game_tilt_to_frame (tilt, difficulty, frame);

    // Select which direction of physical tilt should cause pouring
    parameter POUR_ON_NEGATIVE = 0;
    input [7:0] tilt; // signed two's-complement sensor reading
    input [1:0] difficulty;
    output reg [2:0] frame;

    reg [7:0] tilt_magnitude;
    reg [7:0] threshold_1, threshold_2, threshold_3, threshold_4, threshold_5, threshold_6, threshold_7;

    // Recalculate the frame whenever the sensor reading or difficulty changes
    always @(*) begin

        tilt_magnitude = 8'd0;
        if (POUR_ON_NEGATIVE == 0) begin
            if (!tilt[7]) tilt_magnitude = tilt;
        end

        // Convert a negative two's-complement reading to its positive magnitude
        else begin
            if (tilt[7]) tilt_magnitude = ~tilt + 8'd1;
        end

        // Easy: original thresholds
		  // Medium/hard: reach the same frames at smaller physical tilt angles (higher sensitivity)
        // Lower thresholds make the teapot reach faster pouring frames with less physical tilt
        case (difficulty)
				// Medium
            2'd1: begin
                threshold_1=4;
                threshold_2=11;
                threshold_3=18;
                threshold_4=24;
                threshold_5=30;
                threshold_6=35;
                threshold_7=40;
            end
				
				// Hard
            2'd2: begin
                threshold_1=3;
                threshold_2=8;
                threshold_3=13;
                threshold_4=18;
                threshold_5=22;
                threshold_6=26;
                threshold_7=29;
            end
				
				// default: easy
            default: begin
                threshold_1=5;
                threshold_2=14;
                threshold_3=23;
                threshold_4=32;
                threshold_5=40;
                threshold_6=47;
                threshold_7=53;
            end
        endcase

        if (tilt_magnitude < threshold_1) frame = 3'd0;
        else if (tilt_magnitude < threshold_2) frame = 3'd1;
        else if (tilt_magnitude < threshold_3) frame = 3'd2;
        else if (tilt_magnitude < threshold_4) frame = 3'd3;
        else if (tilt_magnitude < threshold_5) frame = 3'd4;
        else if (tilt_magnitude < threshold_6) frame = 3'd5;
        else if (tilt_magnitude < threshold_7) frame = 3'd6;
        else frame = 3'd7;
    end
endmodule
