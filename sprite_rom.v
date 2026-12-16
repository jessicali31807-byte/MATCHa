module sprite_rom (clock, address, q);
    parameter WIDTH = 1;                // bits per word (teapot pictures: 1 = outline, 0 = nothing)
    parameter DEPTH = 46920;            // number of words (teapot pictures: 230 x 204 pixels)
    parameter ADDR_BITS = 16;           // 2^16 = 65,536 >= 46,920
    parameter INIT_FILE = "teapot_0.mif";

    input clock;
    input [ADDR_BITS-1:0] address;      // address = y * 230 + x
    output [WIDTH-1:0] q;               // word at that address, ready one clock later

    // Read-only memory, same altsyncram block the vga_adapter uses for video memory
    altsyncram rom (
        .clock0 (clock),
        .address_a (address),
        .q_a (q)
    );

    // Settings:
    //   ROM mode -> never written, contents come from INIT_FILE when the FPGA is programmed
    //   address is registered, output is not -> 1 clock from address to data
    defparam
        rom.operation_mode = "ROM",
        rom.intended_device_family = "Cyclone V",
        rom.lpm_type = "altsyncram",
        rom.width_a = WIDTH,
        rom.widthad_a = ADDR_BITS,
        rom.numwords_a = DEPTH,
        rom.outdata_reg_a = "UNREGISTERED",
        rom.address_aclr_a = "NONE",
        rom.outdata_aclr_a = "NONE",
        rom.clock_enable_input_a = "BYPASS",
        rom.clock_enable_output_a = "BYPASS",
        rom.power_up_uninitialized = "FALSE",   // load the MIF, don't start empty
        rom.init_file = INIT_FILE;
endmodule
