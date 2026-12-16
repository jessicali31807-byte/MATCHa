// Draws the teapot tilting and pouring tea into the cup, including overflowing
//
// 30 times a second:
//   1. UPDATE: if the tea in the teapot is above the spout, pour one step:
//                - the teapot's level drops one row every second step (it holds
//                  about two cups)
//                - if the cup isn't full, its level rises one row
//                - if the cup is full, it overflows: tea runs down the outside of
//                  the cup (4 rows per step), then a puddle spreads around its base
//   2. DRAW:   go over every pixel on the screen, one pixel
//              per clock, work out its colour and write it into the vga_adapter's
//              video memory. Layers, bottom to top:
//                 black
//                 puddle under the cup
//                 tea inside the cup (below the cup's tea level, or all of it if overflowing)
//                 tea on the rim and running down the outside (when overflowing)
//                 cup outline (white)
//                 stream of tea from the spout to the cup
//                 tea inside the teapot (below the teapot's tea level)
//                 teapot outline (white)
//
// Game variant: redraw the entire 640 x 480 screen so the HUD and target line
// can be overlaid by game_overlay. One pass takes about 6.15 ms at 50 MHz
//
// Memories used (all loaded from MIF files):
//   teapot_0..7.mif : teapot outline at each angle, 230 x 204, 1 bit (1 = outline)
//   pot_spans.mif   : for each angle and each row of the teapot picture, the first and
//                     last column of the inside of the pot (where tea can be)
//   cup.mif         : cup picture, 68 x 73, 3 bits per pixel:
//                       0 nothing, 1 outline, 2 inside, 3 just outside the cup's sides
//                       (where overflowing tea runs down), 4 top of the rim

module teapot_animation_game (clock, resetn, requested_frame, vga_x, vga_y, vga_color, vga_write,
                         pouring, cup_full, round_reset, pour_enable,
                         cup_amount, overflowing, difficulty);
    input clock;                // 50 MHz
    input resetn;               // active low: game switched off
    input [2:0] requested_frame;       // teapot angle to show, from game_tilt_to_frame
    output [9:0] vga_x;
    output [8:0] vga_y;
    output reg [8:0] vga_color;
    output vga_write;
    output pouring;             // 1 while tea is flowing
    output cup_full;            // 1 when the cup is full
    input round_reset;          // synchronous reset of the liquid and drawing state
    input pour_enable;          // game is active and ready for another pour
    output reg [5:0] cup_amount; // cup level for the game controller
    output overflowing;         // actual spill state
    input [1:0] difficulty;     // 0 easy, 1 medium, 2 hard: changes how fast tea pours

    // ---------------- constants ----------------
    // colours are RRRGGGBBB (3 bits each)
    localparam [8:0] BLACK = 9'b000_000_000;
    localparam [8:0] WHITE = 9'b111_111_111;
    localparam [8:0] TEA   = 9'b010_110_001;   // closest to #50cf2d

    // cup picture values
    localparam [2:0] C_NONE = 3'd0, C_OUTLINE = 3'd1, C_INSIDE = 3'd2, C_SIDE = 3'd3, C_RIM = 3'd4;

    // 50 MHz / 30 = one update every 1/30 s
    parameter [20:0] TICK_MAX = 21'd1666666;

    // area that gets redrawn
    localparam [9:0] AREA_X0 = 10'd0,  AREA_X1 = 10'd639;
    localparam [8:0] AREA_Y0 = 9'd0,   AREA_Y1 = 9'd479;

    // teapot pictures: all 230 x 204
    localparam [9:0] SPR_W = 10'd230;
    localparam [8:0] SPR_H = 9'd204;

    // cup picture: 68 x 73, top-left at (147, 330)
    localparam [9:0] CUP_X = 10'd147, CUP_W = 10'd68;
    localparam [8:0] CUP_Y = 9'd330,  CUP_H = 9'd73;
    localparam [8:0] CUP_BOTTOM  = 9'd400;      // lowest row of the inside of the cup
    localparam [8:0] OPEN_BOTTOM = 9'd349;      // front edge of the cup's opening (stream stops here)
    localparam [5:0] CUP_FULL = 6'd58;          // rows of tea when the cup is full
    localparam [6:0] POT_FULL = 7'd60;          // rows of tea in a full teapot

    // overflow
    localparam [8:0] SIDE_TOP = 9'd341;         // tea starts running down the sides here
    localparam [6:0] DRIP_MAX = 7'd64;          // rows from SIDE_TOP to below the cup's base
    localparam [9:0] PUD_CX = 10'd181;          // puddle centre (under the middle of the cup)
    localparam [8:0] PUD_Y0 = 9'd397;           // puddle top row (8 rows tall, 397..404)
    localparam [6:0] PUD_BASE = 7'd26;          // smallest puddle half-width (about the cup's base)
    localparam [5:0] PUDDLE_MAX = 6'd60;        // how much the puddle can grow

    // ---------------- registers ----------------
    localparam [1:0] S_WAIT = 2'd0, S_UPDATE = 2'd1, S_DRAW = 2'd2, S_FLUSH = 2'd3;
    reg [1:0] state;
    reg [20:0] animation_tick_count;

    reg [2:0] active_frame;            // angle being drawn (copied from requested_frame each update)
    reg [6:0] pot_amount;       // rows of tea left in the teapot
    reg [1:0] pour_tick_count;       // counts updates between pour steps
    reg pot_half_step;               // the teapot's level drops on every second pour step
    reg [6:0] drip_rows;        // how far overflowing tea has run down the cup's sides
    reg [5:0] puddle_size;      // how far the puddle has spread past the cup's base

    reg [9:0] scan_x;                // pixel being looked up (stage 1)
    reg [8:0] scan_y;
    reg [9:0] draw_x;              // pixel being coloured/written (stage 2, one clock later)
    reg [8:0] draw_y;
    reg draw_valid;             // stage 2 pixel is ready to write
    reg draw_in_teapot;         // stage 2 pixel is within the teapot sprite bounds
    reg draw_in_cup;            // stage 2 pixel is within the cup sprite bounds

    // ---------------- per-angle values ----------------
    // teapot_x, teapot_y : screen position of the top-left of the teapot picture
    // spout_x, spout_y : spout tip on screen (where the stream starts)
    // pot_bottom   : lowest screen row of the inside of the teapot
    // pour_min     : rows of tea that stay in the teapot at this angle (tea above the
    //                spout pours out, so it only pours while pot_amount > pour_min)
    // pour_rate    : updates per pour step (smaller = pours faster)
    reg [9:0] teapot_x, spout_x;
    reg [8:0] teapot_y, spout_y, pot_bottom;
    reg [6:0] pour_min;
    reg [2:0] easy_pour_rate;   // original rates, used on easy

    always @(*) begin
        case (active_frame)
            3'd0: begin teapot_x = 10'd262; teapot_y = 9'd172; spout_x = 10'd269; spout_y = 9'd221; pot_bottom = 9'd281; pour_min = 7'd60; easy_pour_rate = 3'd4; end //  0.0 deg
            3'd1: begin teapot_x = 10'd258; teapot_y = 9'd168; spout_x = 10'd265; spout_y = 9'd232; pot_bottom = 9'd278; pour_min = 7'd46; easy_pour_rate = 3'd4; end //  8.6 deg
            3'd2: begin teapot_x = 10'd255; teapot_y = 9'd153; spout_x = 10'd261; spout_y = 9'd242; pot_bottom = 9'd277; pour_min = 7'd35; easy_pour_rate = 3'd4; end // 17.1 deg
            3'd3: begin teapot_x = 10'd251; teapot_y = 9'd137; spout_x = 10'd257; spout_y = 9'd252; pot_bottom = 9'd278; pour_min = 7'd26; easy_pour_rate = 3'd3; end // 25.7 deg
            3'd4: begin teapot_x = 10'd248; teapot_y = 9'd122; spout_x = 10'd253; spout_y = 9'd261; pot_bottom = 9'd279; pour_min = 7'd18; easy_pour_rate = 3'd3; end // 34.3 deg
            3'd5: begin teapot_x = 10'd244; teapot_y = 9'd108; spout_x = 10'd249; spout_y = 9'd270; pot_bottom = 9'd278; pour_min = 7'd8;  easy_pour_rate = 3'd2; end // 42.9 deg
            3'd6: begin teapot_x = 10'd240; teapot_y = 9'd97;  spout_x = 10'd245; spout_y = 9'd278; pot_bottom = 9'd277; pour_min = 7'd0;  easy_pour_rate = 3'd1; end // 51.4 deg
            default: begin teapot_x = 10'd236; teapot_y = 9'd90; spout_x = 10'd241; spout_y = 9'd286; pot_bottom = 9'd277; pour_min = 7'd0; easy_pour_rate = 3'd1; end // 60.0 deg
        endcase
    end

    // ---------------- pour speed by difficulty ----------------
    // pour_rate : updates per pour step (smaller = faster)
    // pour_step : rows added to the cup per pour step (2 = a "glug")
    //   easy   : original rates, always 1 row per step
    //   medium : one notch faster at every angle, always 1 row per step
    //   hard   : fastest rates; steep angles (6, 7) always glug 2 rows, and from
    //            angle 3 up there is a random 1-in-4 chance of a 2-row glug
    // A separate LFSR supplies the randomness for hard-mode glugs
    reg [15:0] glug_random = 16'hBEEF;
    always @(posedge clock) begin
        glug_random <= {glug_random[14:0], glug_random[15] ^
                        glug_random[13] ^ glug_random[12] ^ glug_random[10]};
    end
    wire random_glug = (glug_random[1:0] == 2'b00);   // true about 1 time in 4

    reg [2:0] pour_rate;
    reg [1:0] pour_step;

    always @(*) begin
        pour_rate = easy_pour_rate;
        pour_step = 2'd1;

        case (difficulty)
            2'd1: begin // medium
                if (active_frame <= 3'd2)
                    pour_rate = 3'd3;
                else if (active_frame <= 3'd4)
                    pour_rate = 3'd2;
                else
                    pour_rate = 3'd1;
            end
            2'd2: begin // hard
                if (active_frame <= 3'd2)
                    pour_rate = 3'd2;
                else
                    pour_rate = 3'd1;

                if (active_frame >= 3'd6)
                    pour_step = 2'd2;
                else if (active_frame >= 3'd3 && random_glug)
                    pour_step = 2'd2;
            end
            default: begin // easy: keep the original table
            end
        endcase
    end

    // tea flows whenever the tea is above the spout (even into a full cup)
    assign pouring  = pour_enable && (pot_amount > pour_min);
    assign cup_full = (cup_amount == CUP_FULL);
    assign overflowing = (drip_rows != 7'd0);

    // ---------------- stage 1: memory addresses for pixel (scan_x, scan_y) ----------------
    wire [9:0] teapot_local_x = scan_x - teapot_x;              // position inside the teapot picture
    wire [8:0] teapot_local_y = scan_y - teapot_y;
    wire scan_in_teapot = (scan_x >= teapot_x) && (scan_x < teapot_x + SPR_W) && (scan_y >= teapot_y) && (scan_y < teapot_y + SPR_H);
    
	 // Calculate the ROM address only when scanning inside the teapot sprite
	 reg [15:0] teapot_address;

	 always @(*) begin
		if (scan_in_teapot)
			teapot_address = ({7'd0, teapot_local_y} * 16'd230) + {6'd0, teapot_local_x};
		else
			teapot_address = 16'd0;
	 end
	 
    wire [10:0] span_address = {active_frame, teapot_local_y[7:0]};    // 256 rows per angle

    wire [9:0] cup_local_x = scan_x - CUP_X;              // position inside the cup picture
    wire [8:0] cup_local_y = scan_y - CUP_Y;
    wire scan_in_cup = (scan_x >= CUP_X) && (scan_x < CUP_X + CUP_W) && (scan_y >= CUP_Y) && (scan_y < CUP_Y + CUP_H);
	 
	 // Calculate the ROM address only when scanning inside the cup sprite
	 reg [12:0] cup_address;
	 
	 always @(*) begin
		if (scan_in_cup)
			cup_address = ({4'd0, cup_local_y} * 13'd68) + {3'd0, cup_local_x};
		else
			cup_address = 13'd0;
	 end

    // all 8 teapot ROMs use the same address; the right one is picked below
    wire outline_0, outline_1, outline_2, outline_3, outline_4, outline_5, outline_6, outline_7;
    sprite_rom teapot_rom_0 (clock, teapot_address, outline_0);  defparam teapot_rom_0.INIT_FILE = "teapot_0.mif";
    sprite_rom teapot_rom_1 (clock, teapot_address, outline_1);  defparam teapot_rom_1.INIT_FILE = "teapot_1.mif";
    sprite_rom teapot_rom_2 (clock, teapot_address, outline_2);  defparam teapot_rom_2.INIT_FILE = "teapot_2.mif";
    sprite_rom teapot_rom_3 (clock, teapot_address, outline_3);  defparam teapot_rom_3.INIT_FILE = "teapot_3.mif";
    sprite_rom teapot_rom_4 (clock, teapot_address, outline_4);  defparam teapot_rom_4.INIT_FILE = "teapot_4.mif";
    sprite_rom teapot_rom_5 (clock, teapot_address, outline_5);  defparam teapot_rom_5.INIT_FILE = "teapot_5.mif";
    sprite_rom teapot_rom_6 (clock, teapot_address, outline_6);  defparam teapot_rom_6.INIT_FILE = "teapot_6.mif";
    sprite_rom teapot_rom_7 (clock, teapot_address, outline_7);  defparam teapot_rom_7.INIT_FILE = "teapot_7.mif";

    // inside of the teapot: {first column, last column} for this angle and row
    wire [15:0] pot_span_data;
    sprite_rom spans (clock, span_address, pot_span_data);
        defparam spans.WIDTH = 16;
        defparam spans.DEPTH = 2048;
        defparam spans.ADDR_BITS = 11;
        defparam spans.INIT_FILE = "pot_spans.mif";

    wire [2:0] cup_pixel_type;
    sprite_rom cup (clock, cup_address, cup_pixel_type);
        defparam cup.WIDTH = 3;
        defparam cup.DEPTH = 4964;
        defparam cup.ADDR_BITS = 13;
        defparam cup.INIT_FILE = "cup.mif";

    reg teapot_outline_pixel;
    always @(*) begin
        case (active_frame)
            3'd0: teapot_outline_pixel = outline_0;
            3'd1: teapot_outline_pixel = outline_1;
            3'd2: teapot_outline_pixel = outline_2;
            3'd3: teapot_outline_pixel = outline_3;
            3'd4: teapot_outline_pixel = outline_4;
            3'd5: teapot_outline_pixel = outline_5;
            3'd6: teapot_outline_pixel = outline_6;
            default: teapot_outline_pixel = outline_7;
        endcase
    end

    // ---------------- stage 2: colour of pixel (draw_x, draw_y) ----------------
    // inside the teapot: between the first and last column stored for this row
    wire [9:0] draw_teapot_local_x = draw_x - teapot_x;
    wire inside_pot_span = (draw_teapot_local_x >= {2'd0, pot_span_data[15:8]}) && (draw_teapot_local_x <= {2'd0, pot_span_data[7:0]});

    // tea levels: a pixel is tea if it is within the bottom "amount" rows
    wire [9:0] draw_y_plus_pot = {1'b0, draw_y} + {3'd0, pot_amount};
    wire [9:0] draw_y_plus_cup = {1'b0, draw_y} + {4'd0, cup_amount};
    wire pot_tea_row = (draw_y_plus_pot > {1'b0, pot_bottom});
    wire cup_tea_row = (draw_y_plus_cup > {1'b0, CUP_BOTTOM});

    // Stream: a curve that falls faster the further it gets from the spout
    // For a pixel d columns left of the spout, the stream covers rows
    //     spout_y + d*d/64  down to  spout_y + (d+2)*(d+2)/64 + 1
    // It stops at the tea surface in the cup, or at the front edge of the cup's opening
    wire [9:0] stream_dx = spout_x - draw_x;              // columns left of the spout
    wire [8:0] stream_dy = draw_y - spout_y;              // rows below the spout
    wire [15:0] stream_near_squared = {6'd0, stream_dx} * {6'd0, stream_dx};
    wire [15:0] stream_far_squared  = ({6'd0, stream_dx} + 16'd2) * ({6'd0, stream_dx} + 16'd2);

    wire on_stream = pouring
                  && (draw_x <= spout_x) && (stream_dx < 10'd128)
                  && (draw_y >= spout_y)
                  && ({1'b0, stream_dy} >= stream_near_squared[15:6])
                  && ({1'b0, stream_dy} <= stream_far_squared[15:6] + 10'd1)
                  && !cup_tea_row
                  && (draw_y <= OPEN_BOTTOM);

    // overflowing tea on the sides: from SIDE_TOP down drip_rows rows
    wire side_wet = ({1'b0, draw_y} < {1'b0, SIDE_TOP} + {3'd0, drip_rows});

    // Puddle: a flat oval, 8 rows tall, centred under the cup. Each row is
    // (PUD_BASE + puddle_size - indent) pixels either side of the centre, where the
    // indent rounds off the ends
    reg [9:0] puddle_dx;           // distance from the puddle's centre column
    reg [3:0] puddle_indent;
    wire [8:0] puddle_row = draw_y - PUD_Y0;
    wire in_puddle_rows = (draw_y >= PUD_Y0) && (draw_y <= PUD_Y0 + 9'd7);

    always @(*) begin
        if (draw_x >= PUD_CX)
            puddle_dx = draw_x - PUD_CX;
        else
            puddle_dx = PUD_CX - draw_x;

        case (puddle_row[2:0])
            3'd0: puddle_indent = 4'd8;
            3'd1: puddle_indent = 4'd4;
            3'd2: puddle_indent = 4'd2;
            3'd3: puddle_indent = 4'd1;
            3'd4: puddle_indent = 4'd1;
            3'd5: puddle_indent = 4'd2;
            3'd6: puddle_indent = 4'd4;
            default: puddle_indent = 4'd8;
        endcase
    end

    wire in_puddle = (puddle_size != 6'd0) && in_puddle_rows
                  && (puddle_dx + {6'd0, puddle_indent} <= {3'd0, PUD_BASE} + {4'd0, puddle_size});

    always @(*) begin
        // later lines win, so they go from the bottom layer to the top layer
        vga_color = BLACK;
        if (in_puddle)
            vga_color = TEA;
        if (draw_in_cup && ((cup_pixel_type == C_INSIDE) || (cup_pixel_type == C_RIM)))
            vga_color = BLACK;          // the cup hides the puddle behind it
        if (draw_in_cup && (cup_pixel_type == C_INSIDE) && (cup_tea_row || overflowing))
            vga_color = TEA;
        if (draw_in_cup && (cup_pixel_type == C_RIM) && overflowing)
            vga_color = TEA;
        if (draw_in_cup && (cup_pixel_type == C_SIDE) && overflowing && side_wet)
            vga_color = TEA;
        if (draw_in_cup && (cup_pixel_type == C_OUTLINE))
            vga_color = WHITE;
        if (on_stream)
            vga_color = TEA;
        if (draw_in_teapot && inside_pot_span && pot_tea_row)
            vga_color = TEA;
        if (draw_in_teapot && (teapot_outline_pixel == 1'b1))
            vga_color = WHITE;
    end

    assign vga_x = draw_x;
    assign vga_y = draw_y;
    assign vga_write = draw_valid;

    // ---------------- control ----------------
    always @(posedge clock or negedge resetn) begin
        if (!resetn) begin
            state      <= S_WAIT;
            animation_tick_count <= 21'd0;
            active_frame      <= 3'd0;
            pot_amount <= POT_FULL;
            cup_amount <= 6'd0;
            pour_tick_count <= 2'd0;
            pot_half_step    <= 1'b0;
            drip_rows   <= 7'd0;
            puddle_size <= 6'd0;
            scan_x <= AREA_X0;   scan_y <= AREA_Y0;
            draw_x <= 10'd0;   draw_y <= 9'd0;
            draw_valid  <= 1'b0;
            draw_in_teapot <= 1'b0;
            draw_in_cup <= 1'b0;
        end
        else if (round_reset) begin
            state      <= S_WAIT;
            animation_tick_count <= TICK_MAX; // redraw the new round immediately
            active_frame      <= 3'd0;
            pot_amount <= POT_FULL;
            cup_amount <= 6'd0;
            pour_tick_count <= 2'd0;
            pot_half_step    <= 1'b0;
            drip_rows   <= 7'd0;
            puddle_size <= 6'd0;
            scan_x <= AREA_X0;   scan_y <= AREA_Y0;
            draw_x <= 10'd0;   draw_y <= 9'd0;
            draw_valid  <= 1'b0;
            draw_in_teapot <= 1'b0;
            draw_in_cup <= 1'b0;
        end
        else begin
            // 30 Hz timer
            if (animation_tick_count == TICK_MAX)
                animation_tick_count <= 21'd0;
            else
                animation_tick_count <= animation_tick_count + 1'b1;

            case (state)
                S_WAIT: begin
                    draw_valid <= 1'b0;
                    if (animation_tick_count == TICK_MAX) begin
                        active_frame <= requested_frame;
                        state <= S_UPDATE;
                    end
                end

                S_UPDATE: begin
                    // pour one step every pour_rate updates
                    if (pouring) begin
                        if ({1'b0, pour_tick_count} + 3'd1 >= pour_rate) begin
                            pour_tick_count <= 2'd0;

                            // teapot: one row lower every second step,
                            // or every step when this step is a 2-row glug
                            if (pour_step == 2'd2)
                                pot_amount <= pot_amount - 7'd1;
                            else begin
                                pot_half_step <= ~pot_half_step;
                                if (pot_half_step)
                                    pot_amount <= pot_amount - 7'd1;
                            end

                            // cup: fill it (1 or 2 rows), then overflow down the sides, then spread a puddle
                            // a 2-row glug that would go past full just fills the cup to the top
                            if (cup_amount + {4'd0, pour_step} <= CUP_FULL)
                                cup_amount <= cup_amount + {4'd0, pour_step};
                            else if (cup_amount < CUP_FULL)
                                cup_amount <= CUP_FULL;
                            else if (drip_rows < DRIP_MAX)
                                drip_rows <= drip_rows + 7'd4;
                            else if (puddle_size < PUDDLE_MAX)
                                puddle_size <= puddle_size + 6'd1;
                        end
                        else
                            pour_tick_count <= pour_tick_count + 2'd1;
                    end
                    else
                        pour_tick_count <= 2'd0;

                    scan_x <= AREA_X0;
                    scan_y <= AREA_Y0;
                    state <= S_DRAW;
                end

                S_DRAW: begin
                    // pass this pixel to stage 2 (memory data arrives next clock)
                    draw_x <= scan_x;
                    draw_y <= scan_y;
                    draw_in_teapot <= scan_in_teapot;
                    draw_in_cup <= scan_in_cup;
                    draw_valid <= 1'b1;

                    if (scan_x == AREA_X1) begin
                        scan_x <= AREA_X0;
                        if (scan_y == AREA_Y1)
                            state <= S_FLUSH;
                        else
                            scan_y <= scan_y + 9'd1;
                    end
                    else
                        scan_x <= scan_x + 10'd1;
                end

                S_FLUSH: begin
                    // the last pixel is written during this clock
                    draw_valid <= 1'b0;
                    state <= S_WAIT;
                end
            endcase
        end
    end
endmodule
