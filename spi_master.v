// Reusable, single-register Serial Peripheral Interface (SPI) master for the ADXL345.
// 4-wire SPI, SCLK is idle high; change on falling edges, sample on rising edges; most-significant bit first.
// One communication = 8 command bits + 8 data bits (16 SCLK cycles).
// Read: requesting data of ADXL345, the transmitted data byte is dummy 0x00.
// Writes: changing contents of ADXL345, the transmitted data byte is write_data.
module spi_master (clk, reset_n, start, read_nwrite, reg_addr, write_data, read_data, 
											busy, done, spi_cs_n, spi_sclk, spi_mosi, spi_miso);
	 input clk, reset_n;
    input start;       // Request to begin a transaction
    input read_nwrite; // 1: read, 0: write
    input [5:0] reg_addr;    // ADXL345 register address, 0x00..0x3F
    input [7:0] write_data;  // Byte to send for write operations
    output reg [7:0] read_data;  // Byte received during data phase
    output reg busy;
    output reg done;        // One-clk pulse when transaction completes
    output reg spi_cs_n;    // Active-low chip select
    output reg spi_sclk;
    output reg spi_mosi;
    input spi_miso;
	 
	 parameter integer HALF_PERIOD = 25; // 50 MHz / (2*25) = 1 MHz SCLK
	 
	 // FSM states
	 // IDLE: wait for request
	 // SHIFT: transmit and receive bits
	 // FINISH: end communication and save result
    localparam [1:0] ST_IDLE = 2'd0,
                     ST_SHIFT = 2'd1,
                     ST_FINISH = 2'd2;

    reg [1:0] state;
    reg [15:0] half_count;  // Count FPGA clocks per half SPI period
    reg [4:0] bit_index;   // Counts which bit of the transaction is currently being transferred (15...0)
									// First 8 bits: command byte, last 8 bits: data byte
    reg [15:0] tx_shift;   // Outgoing command/outgoing data
    reg [7:0] rx_shift;    // Incoming byte collected during final 8 bits

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin // reset
            state       <= ST_IDLE;
            half_count  <= 16'd0;
            bit_index   <= 5'd15;
            tx_shift    <= 16'd0;
            rx_shift    <= 8'd0;
            read_data   <= 8'd0;
            busy        <= 1'b0;
            done        <= 1'b0;
            spi_cs_n    <= 1'b1;
            spi_sclk    <= 1'b1; // idle high
            spi_mosi    <= 1'b0;
        end 
		  else begin
            done <= 1'b0; // Default: pulse only on completion

            case (state)
                ST_IDLE: begin // waits until controller requests an SPI transaction
                    busy       <= 1'b0;
                    spi_cs_n   <= 1'b1; // chip is deselected
                    spi_sclk   <= 1'b1;
                    spi_mosi   <= 1'b0;
                    half_count <= 16'd0;

                    if (start) begin // prepare for transaction
                        // Command byte = {R/W, MB=0, 6-bit register address}
                        // MB=0 means single-byte transfers.
                        tx_shift   <= {{read_nwrite, 1'b0, reg_addr},
                                       (read_nwrite ? 8'h00 : write_data)}; // if read_nwrite = 0, transmit write_data
                        rx_shift   <= 8'h00;
                        bit_index  <= 5'd15;
                        busy       <= 1'b1; // communication active
                        spi_cs_n   <= 1'b0; // select the sensor (chip-select)
                        state      <= ST_SHIFT;
                    end
                end

                ST_SHIFT: begin
                    if (half_count == HALF_PERIOD - 1) begin // true when half_count = 24
                        half_count <= 16'd0; // reset slow counter

                        if (spi_sclk) begin
                            // Falling SCLK: present the next outgoing bit
                            spi_sclk <= 1'b0;
                            spi_mosi <= tx_shift[15];
                        end else begin
                            // Rising SCLK: sensor and FPGA sample data
                            spi_sclk <= 1'b1;

                            // Ignore received bits during the command byte
                            // Capture only the second (data) byte.
                            if (bit_index < 8)
                                rx_shift <= {rx_shift[6:0], spi_miso}; // shifts receive reg left

                            // Move the next TX bit into the MSB position
                            tx_shift <= {tx_shift[14:0], 1'b0};

                            if (bit_index == 0)
                                state <= ST_FINISH;
                            else
                                bit_index <= bit_index - 1'b1; // bit counter decreases (15...0)
																					// once bit 0 transferred, FSM moves to ST_FINISH
                        end
                    end else begin
                        half_count <= half_count + 1'b1; // increase slow counter
                    end
                end

                ST_FINISH: begin
                    // Terminate the transaction and publish the received data
                    spi_cs_n  <= 1'b1;
                    spi_sclk  <= 1'b1;
                    spi_mosi  <= 1'b0;
                    read_data <= rx_shift; // save received byte
                    busy      <= 1'b0;
                    done      <= 1'b1;
                    state     <= ST_IDLE;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end
endmodule
