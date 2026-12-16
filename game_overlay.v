// overlays text and target line on the animation's pixel stream
// Each character occupies a 16x16 cell (5x7 font magnified 2x)
module game_overlay (pixel_x, pixel_y, scene_color, difficulty, target_level, score_bcd,
                     feedback, pixel_color, lives, game_over, show_target);

    input [9:0] pixel_x;
    input [8:0] pixel_y;
    input [8:0] scene_color;

    // Current game values supplied by the game controller
    input [1:0] difficulty, feedback;
    input [5:0] target_level;
    input [23:0] score_bcd;
    output reg [8:0] pixel_color;
    input [1:0] lives;          // hearts still full (0 to 3)
    input game_over;            // show the failure screen
    input show_target;          // draw the target line (hard mode hides it after 2 s)

    // ASCII code for the character at the current screen position
    reg [7:0] character;
    wire [5:0] cell_column;
    wire [4:0] cell_row;
    wire [2:0] glyph_x, glyph_y;

    // Split the pixel coordinates into character-cell coordinates and local font coordinates
    assign cell_column = pixel_x[9:4]; // divide by 16 to find character column
    assign cell_row = pixel_y[8:4];
    assign glyph_x = pixel_x[3:1]; // divide by 2 inside the 16x16 cell
    assign glyph_y = pixel_y[3:1];

    // Select ASCII character for a screen cell. Blank cells contain a space
    always @(*) begin
        character = " ";

        // Concatenate the five row bits and six column bits to form row * 64 + column
        case ({cell_row, cell_column})

            // Top-left instruction: Press KEY0 to score
            11'd65: character = "P";
            11'd66: character = "r";
            11'd67: character = "e";
            11'd68: character = "s";
            11'd69: character = "s";
            11'd71: character = "K";
            11'd72: character = "E";
            11'd73: character = "Y";
            11'd74: character = "0";
            11'd76: character = "t";
            11'd77: character = "o";
            11'd79: character = "s";
            11'd80: character = "c";
            11'd81: character = "o";
            11'd82: character = "r";
            11'd83: character = "e";

            // Top-right instruction: KEY1 selects easy
            11'd91: character = "K";
            11'd92: character = "E";
            11'd93: character = "Y";
            11'd94: character = "1";
            11'd95: character = ":";
            11'd97: character = "e";
            11'd98: character = "a";
            11'd99: character = "s";
            11'd100: character = "y";

            // Second top-left instruction: Use SW1 to start new game
            11'd129: character = "U";
            11'd130: character = "s";
            11'd131: character = "e";
            11'd133: character = "S";
            11'd134: character = "W";
            11'd135: character = "1";
            11'd137: character = "t";
            11'd138: character = "o";
            11'd140: character = "s";
            11'd141: character = "t";
            11'd142: character = "a";
            11'd143: character = "r";
            11'd144: character = "t";
            11'd146: character = "n";
            11'd147: character = "e";
            11'd148: character = "w";
            11'd150: character = "g";
            11'd151: character = "a";
            11'd152: character = "m";
            11'd153: character = "e";

            // Top-right instruction: KEY2 selects medium
            11'd155: character = "K";
            11'd156: character = "E";
            11'd157: character = "Y";
            11'd158: character = "2";
            11'd159: character = ":";
            11'd161: character = "m";
            11'd162: character = "e";
            11'd163: character = "d";
            11'd164: character = "i";
            11'd165: character = "u";
            11'd166: character = "m";

            // Top-right instruction: KEY3 selects hard
            11'd219: character = "K";
            11'd220: character = "E";
            11'd221: character = "Y";
            11'd222: character = "3";
            11'd223: character = ":";
            11'd225: character = "h";
            11'd226: character = "a";
            11'd227: character = "r";
            11'd228: character = "d";

            // Bottom-left level label
            11'd1793: character = "L";
            11'd1794: character = "e";
            11'd1795: character = "v";
            11'd1796: character = "e";
            11'd1797: character = "l";
            11'd1798: character = ":";

            // Bottom-right score label
            11'd1818: character = "S";
            11'd1819: character = "c";
            11'd1820: character = "o";
            11'd1821: character = "r";
            11'd1822: character = "e";
            11'd1823: character = ":";

            // Convert each BCD digit into its ASCII character by adding hexadecimal 30
            11'd1825: character = 8'h30 + {4'd0, score_bcd[23:20]}; // score digit 1
            11'd1826: character = 8'h30 + {4'd0, score_bcd[19:16]}; // score digit 2
            11'd1827: character = 8'h30 + {4'd0, score_bcd[15:12]}; // score digit 3
            11'd1828: character = 8'h30 + {4'd0, score_bcd[11:8]}; // score digit 4
            11'd1829: character = 8'h30 + {4'd0, score_bcd[7:4]}; // score digit 5
            11'd1830: character = 8'h30 + {4'd0, score_bcd[3:0]}; // score digit 6

            // Select each letter of the difficulty name and use spaces for unused cells
            11'd1800: begin // level character 1
                case (difficulty)
                    2'd1: character = "m";
                    2'd2: character = "h";
                    default: character = "e";
                endcase
            end
            11'd1801: begin // level character 2
                case (difficulty)
                    2'd1: character = "e";
                    2'd2: character = "a";
                    default: character = "a";
                endcase
            end
            11'd1802: begin // level character 3
                case (difficulty)
                    2'd1: character = "d";
                    2'd2: character = "r";
                    default: character = "s";
                endcase
            end
            11'd1803: begin // level character 4
                case (difficulty)
                    2'd1: character = "i";
                    2'd2: character = "d";
                    default: character = "y";
                endcase
            end
            11'd1804: begin // level character 5
                case (difficulty)
                    2'd1: character = "u";
                    2'd2: character = " ";
                    default: character = " ";
                endcase
            end
            11'd1805: begin // level character 6
                case (difficulty)
                    2'd1: character = "m";
                    2'd2: character = " ";
                    default: character = " ";
                endcase
            end

            // Feedback text on row 4, selected by the two-bit feedback value
            11'd269: begin
                case (feedback)
                    2'd2: character = "n";
                    default: character = " ";
                endcase
            end
            11'd270: begin
                case (feedback)
                    2'd2: character = "o";
                    default: character = " ";
                endcase
            end
            11'd271: begin
                case (feedback)
                    2'd1: character = "N";
                    2'd2: character = "t";
                    default: character = " ";
                endcase
            end
            11'd272: begin
                case (feedback)
                    2'd1: character = "i";
                    2'd3: character = "o";
                    default: character = " ";
                endcase
            end
            11'd273: begin
                case (feedback)
                    2'd1: character = "c";
                    2'd2: character = "e";
                    2'd3: character = "v";
                    default: character = " ";
                endcase
            end
            11'd274: begin
                case (feedback)
                    2'd1: character = "e";
                    2'd2: character = "n";
                    2'd3: character = "e";
                    default: character = " ";
                endcase
            end
            11'd275: begin
                case (feedback)
                    2'd2: character = "o";
                    2'd3: character = "r";
                    default: character = " ";
                endcase
            end
            11'd276: begin
                case (feedback)
                    2'd1: character = "p";
                    2'd2: character = "u";
                    2'd3: character = "f";
                    default: character = " ";
                endcase
            end
            11'd277: begin
                case (feedback)
                    2'd1: character = "o";
                    2'd2: character = "g";
                    2'd3: character = "l";
                    default: character = " ";
                endcase
            end
            11'd278: begin
                case (feedback)
                    2'd1: character = "u";
                    2'd2: character = "h";
                    2'd3: character = "o";
                    default: character = " ";
                endcase
            end
            11'd279: begin
                case (feedback)
                    2'd1: character = "r";
                    2'd3: character = "w";
                    default: character = " ";
                endcase
            end
            11'd280: begin
                case (feedback)
                    2'd1: character = "!";
                    2'd2: character = "t";
                    default: character = " ";
                endcase
            end
            11'd281: begin
                case (feedback)
                    2'd2: character = "e";
                    default: character = " ";
                endcase
            end
            11'd282: begin
                case (feedback)
                    2'd2: character = "a";
                    default: character = " ";
                endcase
            end
            default: character = " ";
        endcase

        // Failure screen: replace all the normal text with GAME OVER, the score and how to restart
        if (game_over) begin
            character = " ";
            case ({cell_row, cell_column})
                // Row 12: GAME OVER
                11'd783: character = "G";
                11'd784: character = "A";
                11'd785: character = "M";
                11'd786: character = "E";
                11'd788: character = "O";
                11'd789: character = "V";
                11'd790: character = "E";
                11'd791: character = "R";

                // Row 14: Score: dddddd
                11'd909: character = "S";
                11'd910: character = "c";
                11'd911: character = "o";
                11'd912: character = "r";
                11'd913: character = "e";
                11'd914: character = ":";
                11'd916: character = 8'h30 + {4'd0, score_bcd[23:20]};
                11'd917: character = 8'h30 + {4'd0, score_bcd[19:16]};
                11'd918: character = 8'h30 + {4'd0, score_bcd[15:12]};
                11'd919: character = 8'h30 + {4'd0, score_bcd[11:8]};
                11'd920: character = 8'h30 + {4'd0, score_bcd[7:4]};
                11'd921: character = 8'h30 + {4'd0, score_bcd[3:0]};

                // Row 16: Use SW1 to start new game
                11'd1031: character = "U";
                11'd1032: character = "s";
                11'd1033: character = "e";
                11'd1035: character = "S";
                11'd1036: character = "W";
                11'd1037: character = "1";
                11'd1039: character = "t";
                11'd1040: character = "o";
                11'd1042: character = "s";
                11'd1043: character = "t";
                11'd1044: character = "a";
                11'd1045: character = "r";
                11'd1046: character = "t";
                11'd1048: character = "n";
                11'd1049: character = "e";
                11'd1050: character = "w";
                11'd1052: character = "g";
                11'd1053: character = "a";
                11'd1054: character = "m";
                11'd1055: character = "e";
                default: character = " ";
            endcase
        end
    end

    // ---------------- hearts (lives) ----------------
    // Three 15 x 13 pixel-art hearts, drawn 2x (30 x 26 on screen),
    // in the top-right corner just under the KEY1-3 instructions
    // Heart 0 starts at x = 540, heart 1 at 572, heart 2 at 604; all at y = 68
    localparam [8:0] HEART_Y = 9'd68;

    reg in_heart_box;
    reg [1:0] heart_index;
    reg [9:0] heart_left;

    always @(*) begin
        in_heart_box = 1'b0;
        heart_index = 2'd0;
        heart_left = 10'd540;
        if (pixel_y >= HEART_Y && pixel_y < HEART_Y + 9'd26) begin
            if (pixel_x >= 10'd540 && pixel_x < 10'd570) begin
                in_heart_box = 1'b1; heart_index = 2'd0; heart_left = 10'd540;
            end
            else if (pixel_x >= 10'd572 && pixel_x < 10'd602) begin
                in_heart_box = 1'b1; heart_index = 2'd1; heart_left = 10'd572;
            end
            else if (pixel_x >= 10'd604 && pixel_x < 10'd634) begin
                in_heart_box = 1'b1; heart_index = 2'd2; heart_left = 10'd604;
            end
        end
    end

    // Position inside the 15 x 13 heart picture (divide by 2 for the 2x scale)
    wire [9:0] heart_local_x = pixel_x - heart_left;
    wire [8:0] heart_local_y = pixel_y - HEART_Y;
    wire [3:0] heart_col = heart_local_x[4:1];   // 0..14
    wire [3:0] heart_row = heart_local_y[4:1];   // 0..12

    // One 15-bit row per mask, leftmost pixel in the most significant bit
    // outline = black border, red = fill, shine = white highlight
    reg [14:0] heart_outline_bits, heart_red_bits, heart_shine_bits;

    always @(*) begin
        heart_shine_bits = 15'b000000000000000;
        case (heart_row)
            4'd0:  begin heart_outline_bits = 15'b001111000111100; heart_red_bits = 15'b000000000000000; end
            4'd1:  begin heart_outline_bits = 15'b010000101000010; heart_red_bits = 15'b001111000111100; end
            4'd2:  begin heart_outline_bits = 15'b100000010000001; heart_red_bits = 15'b011001101111110;
                         heart_shine_bits   = 15'b000110000000000; end
            4'd3:  begin heart_outline_bits = 15'b100000000000001; heart_red_bits = 15'b010011111111110;
                         heart_shine_bits   = 15'b001100000000000; end
            4'd4:  begin heart_outline_bits = 15'b100000000000001; heart_red_bits = 15'b010111111111110;
                         heart_shine_bits   = 15'b001000000000000; end
            4'd5:  begin heart_outline_bits = 15'b100000000000001; heart_red_bits = 15'b011111111111110; end
            4'd6:  begin heart_outline_bits = 15'b010000000000010; heart_red_bits = 15'b001111111111100; end
            4'd7:  begin heart_outline_bits = 15'b001000000000100; heart_red_bits = 15'b000111111111000; end
            4'd8:  begin heart_outline_bits = 15'b000100000001000; heart_red_bits = 15'b000011111110000; end
            4'd9:  begin heart_outline_bits = 15'b000010000010000; heart_red_bits = 15'b000001111100000; end
            4'd10: begin heart_outline_bits = 15'b000001000100000; heart_red_bits = 15'b000000111000000; end
            4'd11: begin heart_outline_bits = 15'b000000101000000; heart_red_bits = 15'b000000010000000; end
            4'd12: begin heart_outline_bits = 15'b000000010000000; heart_red_bits = 15'b000000000000000; end
            default: begin heart_outline_bits = 15'd0; heart_red_bits = 15'd0; end
        endcase
    end

    wire heart_outline_pixel = in_heart_box && heart_outline_bits[4'd14 - heart_col];
    wire heart_red_pixel     = in_heart_box && heart_red_bits[4'd14 - heart_col];
    wire heart_shine_pixel   = in_heart_box && heart_shine_bits[4'd14 - heart_col];

    // Hearts to the right are full; lost hearts empty from the left
    // (heart 0 empties first, heart 2 last)
    wire heart_full = ({1'b0, heart_index} + {1'b0, lives} >= 3'd3);

    // Convert the ASCII character to a 5x7 monochrome glyph
    wire text_pixel;
    game_font font (character, glyph_x, glyph_y, text_pixel);

    // cup_tea_row uses pixel_y + cup_amount > 400
	 // Therefore the first filled cell_row at the target is 401 - target_level
    wire [8:0] target_y;
    assign target_y = 9'd401 - {3'd0, target_level};

    // Combine the scene, white target line and text without changing the write coordinates
    always @(*) begin
        pixel_color = scene_color; // keep the original animation by default

        // Failure screen: black background instead of the teapot scene
        if (game_over)
            pixel_color = 9'b000_000_000;

        // Golden yellow target line across cup, closest 9-bit colour to #fcba03
        // (hidden on hard after 2 s, and on the failure screen)
        if (show_target && !game_over && pixel_y == target_y && pixel_x >= 10'd147 && pixel_x <= 10'd214)
            pixel_color = 9'b111_101_000;

        // Hearts: full = red with white shine, lost = grey outline only
        if (heart_full) begin
            if (heart_outline_pixel)
                pixel_color = 9'b000_000_000;
            if (heart_red_pixel)
                pixel_color = 9'b111_000_000;
            if (heart_shine_pixel)
                pixel_color = 9'b111_111_111;
        end
        else begin
            if (heart_outline_pixel)
                pixel_color = 9'b011_011_011;
            if (heart_red_pixel || heart_shine_pixel)
                pixel_color = 9'b000_000_000;
        end

        // Lit font pixels
        if (text_pixel) begin
            if (game_over && cell_row == 5'd12)
                pixel_color = 9'b111_000_000; // GAME OVER: red
            else if (game_over)
                pixel_color = 9'b111_111_111;
            else if (cell_row == 5'd4 && feedback == 2'd1)
                pixel_color = 9'b010_111_010; // success: green
            else if (cell_row == 5'd4 && feedback != 2'd0)
                pixel_color = 9'b111_010_010; // failure: red
            else
                pixel_color = 9'b111_111_111; // instructions, score, level
        end
    end

endmodule

// A combinational font ROM implemented with case statements
module game_font (character, glyph_x, glyph_y, glyph_lit);
    input [7:0] character; // 8-bit ASCII code of character
    input [2:0] glyph_x, glyph_y; // horizontal and vertical coordinates within character pattern
    output reg glyph_lit;

    // Store seven rows of five bits in a single 35-bit character pattern
    reg [34:0] glyph; // stores entire character bitmap
    reg [4:0] glyph_row_bits; // stores one row of bitmap

    always @(*) begin

        // Select the bitmap for the ASCII character, with the top row in the most significant bits
        case (character)
            "!": glyph = 35'b00100_00100_00100_00100_00100_00000_00100;

            // Decimal digit patterns used by the score and button instructions
            "0": glyph = 35'b01110_10001_10011_10101_11001_10001_01110;
            "1": glyph = 35'b00100_01100_00100_00100_00100_00100_01110;
            "2": glyph = 35'b01110_10001_00001_00010_00100_01000_11111;
            "3": glyph = 35'b11110_00001_00001_01110_00001_00001_11110;
            "4": glyph = 35'b00010_00110_01010_10010_11111_00010_00010;
            "5": glyph = 35'b11111_10000_10000_11110_00001_00001_11110;
            "6": glyph = 35'b01110_10000_10000_11110_10001_10001_01110;
            "7": glyph = 35'b11111_00001_00010_00100_01000_01000_01000;
            "8": glyph = 35'b01110_10001_10001_01110_10001_10001_01110;
            "9": glyph = 35'b01110_10001_10001_01111_00001_00001_01110;
            ":": glyph = 35'b00000_00100_00100_00000_00100_00100_00000;

            // Uppercase character patterns
            "A": glyph = 35'b01110_10001_10001_11111_10001_10001_10001;
            "G": glyph = 35'b01110_10001_10000_10111_10001_10001_01111;
            "M": glyph = 35'b10001_11011_10101_10101_10001_10001_10001;
            "O": glyph = 35'b01110_10001_10001_10001_10001_10001_01110;
            "R": glyph = 35'b11110_10001_10001_11110_10100_10010_10001;
            "V": glyph = 35'b10001_10001_10001_10001_10001_01010_00100;
            "E": glyph = 35'b11111_10000_10000_11110_10000_10000_11111;
            "K": glyph = 35'b10001_10010_10100_11000_10100_10010_10001;
            "L": glyph = 35'b10000_10000_10000_10000_10000_10000_11111;
            "N": glyph = 35'b10001_11001_10101_10011_10001_10001_10001;
            "P": glyph = 35'b11110_10001_10001_11110_10000_10000_10000;
            "S": glyph = 35'b01111_10000_10000_01110_00001_00001_11110;
            "U": glyph = 35'b10001_10001_10001_10001_10001_10001_01110;
            "W": glyph = 35'b10001_10001_10001_10101_10101_11011_10001;
            "Y": glyph = 35'b10001_10001_01010_00100_00100_00100_00100;

            // Lowercase character patterns
            "a": glyph = 35'b00000_00000_01110_00001_01111_10001_01111;
            "c": glyph = 35'b00000_00000_01111_10000_10000_10000_01111;
            "d": glyph = 35'b00001_00001_01101_10011_10001_10001_01111;
            "e": glyph = 35'b00000_00000_01110_10001_11111_10000_01111;
            "f": glyph = 35'b00110_01001_01000_11100_01000_01000_01000;
            "g": glyph = 35'b00000_01111_10001_10001_01111_00001_01110;
            "h": glyph = 35'b10000_10000_10110_11001_10001_10001_10001;
            "i": glyph = 35'b00100_00000_01100_00100_00100_00100_01110;
            "l": glyph = 35'b01100_00100_00100_00100_00100_00100_01110;
            "m": glyph = 35'b00000_00000_11010_10101_10101_10101_10101;
            "n": glyph = 35'b00000_00000_10110_11001_10001_10001_10001;
            "o": glyph = 35'b00000_00000_01110_10001_10001_10001_01110;
            "p": glyph = 35'b00000_11110_10001_10001_11110_10000_10000;
            "r": glyph = 35'b00000_00000_10110_11001_10000_10000_10000;
            "s": glyph = 35'b00000_00000_01111_10000_01110_00001_11110;
            "t": glyph = 35'b01000_01000_11100_01000_01000_01001_00110;
            "u": glyph = 35'b00000_00000_10001_10001_10001_10011_01101;
            "v": glyph = 35'b00000_00000_10001_10001_10001_01010_00100;
            "w": glyph = 35'b00000_00000_10001_10001_10101_10101_01010;
            "y": glyph = 35'b00000_10001_10001_10001_01111_00001_01110;
            default: glyph = 35'd0;
        endcase

        // Extract the five bits for the requested row, or zero for the padding row
        case (glyph_y)
            3'd0: glyph_row_bits = glyph[34:30];
            3'd1: glyph_row_bits = glyph[29:25];
            3'd2: glyph_row_bits = glyph[24:20];
            3'd3: glyph_row_bits = glyph[19:15];
            3'd4: glyph_row_bits = glyph[14:10];
            3'd5: glyph_row_bits = glyph[9:5];
            3'd6: glyph_row_bits = glyph[4:0];
            default: glyph_row_bits = 5'd0;
        endcase

        // Read the selected column, keeping the remaining three columns blank for spacing
        glyph_lit = 1'b0;
        if (glyph_x < 3'd5)
            glyph_lit = glyph_row_bits[4 - glyph_x]; // MSB is the leftmost pixel
    end

endmodule
