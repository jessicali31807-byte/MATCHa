module tilt_reader (CLOCK_50, resetn, tilt, GPIO_0);
    input CLOCK_50;
    input resetn;
    output reg [7:0] tilt;
    inout [35:0] GPIO_0;

    wire sclk, mosi, miso, cs_n;
    wire [7:0] received_byte;
    wire spi_busy, spi_done;
    reg request;

    assign GPIO_0[0] = sclk;
    assign GPIO_0[1] = mosi;
    assign miso = GPIO_0[2];
    assign GPIO_0[3] = cs_n;
    assign GPIO_0[35:4] = 32'bz;

       // Setup steps:
    //   step 0: write 0x04 to DATA_FORMAT (0x31) -> tilt fits in one signed byte (1 g = 64)
    //   step 1: write 0x08 to POWER_CTL   (0x2D) -> start measuring
    //   step 2: read DATAX1 (0x33), repeat forever
    reg [1:0] step;
    wire read_nwrite;
    wire [5:0] reg_addr;
    wire [7:0] write_data;
    assign read_nwrite = (step == 2'd2);
    assign reg_addr    = (step == 2'd0) ? 6'h31 : (step == 2'd1) ? 6'h2D : 6'h33;
    assign write_data  = (step == 2'd0) ? 8'h04 : 8'h08;
	 
    spi_master spi (CLOCK_50, resetn, request, read_nwrite, reg_addr, write_data,
                    received_byte, spi_busy, spi_done, cs_n, sclk, mosi, miso);

    // FSM: PAUSE 10 ms -> SEND one transaction -> WAIT for it to finish -> back to PAUSE
    localparam [1:0] PAUSE = 2'd0, SEND = 2'd1, WAIT = 2'd2;
    reg [1:0] state;
    reg [18:0] pause_count;     // 500,000 clocks at 50 MHz = 10 ms

    // Averaging: add up 8 readings, then divide by 8.
    // Copying bit 7 into the 3 new top bits keeps negative readings negative,
    // so the sum works without declaring anything signed.
    reg [2:0] sample_count;
    reg [10:0] sum;
    wire [10:0] total;
    assign total = sum + {{3{received_byte[7]}}, received_byte};

    always @(posedge CLOCK_50 or negedge resetn) begin
        if (!resetn) begin
            state        <= PAUSE;
            step         <= 2'd0;
            pause_count  <= 19'd0;
            request      <= 1'b0;
            sample_count <= 3'd0;
            sum          <= 11'd0;
            tilt         <= 8'd0;
        end
        else begin
            request <= 1'b0;
            case (state)
                PAUSE: begin
                    if (pause_count == 19'd499999) begin
                        pause_count <= 19'd0;
                        state <= SEND;
                    end
                    else
                        pause_count <= pause_count + 1'b1;
                end
                SEND: begin
                    request <= 1'b1;
                    state <= WAIT;
                end
                WAIT: begin
                    if (spi_done) begin
                        if (step != 2'd2)
                            step <= step + 1'b1;        // next setup write
                        else begin
                            sample_count <= sample_count + 1'b1;
                            if (sample_count == 3'd7) begin
                                tilt <= total[10:3];    // average of 8 readings
                                sum  <= 11'd0;
                            end
                            else
                                sum <= total;
                        end
                        state <= PAUSE;
                    end
                end
                default: state <= PAUSE;
            endcase
        end
    end
endmodule
