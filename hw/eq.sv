`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 11/15/2026 03:10:49 PM
// Design Name: 
// Module Name: eq
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////


module eq #(
    parameter C_S_AXI_ADDR_WIDTH = 9, 
    parameter C_S_AXI_DATA_WIDTH = 32, 
    parameter RAM_ADDR_WIDTH = 6, 
    parameter RAM_WIDTH = 16, 
    parameter FILTER_TAPS = 279
) (
        // Axi4Lite Bus
        input logic S_AXI_ACLK,
        input  logic  S_AXI_ARESETN,
        input  logic  [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_AWADDR,
        input  logic  S_AXI_AWVALID,
        output logic  S_AXI_AWREADY,
        input  logic  [C_S_AXI_DATA_WIDTH-1:0] S_AXI_WDATA,
        input  logic  [3:0] S_AXI_WSTRB,
        input  logic  S_AXI_WVALID,
        output logic  S_AXI_WREADY,
        input  logic  [C_S_AXI_ADDR_WIDTH-1:0] S_AXI_ARADDR,
        input  logic  S_AXI_ARVALID,
        output logic  S_AXI_ARREADY,
        output logic  [C_S_AXI_DATA_WIDTH-1:0] S_AXI_RDATA,
        output logic  [1:0] S_AXI_RRESP,
        output logic  S_AXI_RVALID,
        input  logic  S_AXI_RREADY,
        output logic  [1:0] S_AXI_BRESP,
        output logic  S_AXI_BVALID,
        input  logic  S_AXI_BREADY,
        // SPI bus for ADC
        input logic SDO_ADC,
        output logic SCK_ADC,
        output logic CONV_ADC,
        output logic SDI_ADC,
        // SPI bus for DAC
        input logic SDO_DAC,
        output logic SCK_DAC,
        output logic CONV_DAC,
        output logic SDI_DAC
    );
    
    // FSM States
    typedef enum logic [3:0] {RESET, INIT, WR_FILTER, WR_BUFFER, EN1, EN2, EN3, SAMPLE, POLL_DATAPATH, POLL_SPI} Statetype;
    Statetype state, nextState;

    // Address map
    localparam [8:0] RESET_ADDR = 9'h000; // Write to Address 000 to reset the equalizer
    localparam [8:0] DSP_CONVOLUTION_ADDR = 9'h001; // Address for convolution using the left channel
    localparam [8:0] DSP_CONVOLUTION_ADDR_RIGHT = 9'h002; // Address for convolution using the right channel
    loclaparam [8:0] DSP_CHANNEL_SEL_ADDR = 9'h003; // Address for selecting the channel to write buffer values to
    localparam [8:0] DSP_BUFFER_WRITE_ADDR = 9'h004; // Address for writing buffer coefficients to the left channel
    localparam [8:0] DSP_BUFFER_WRITE_ADDR_RIGHT = 9'h005; // Address for writing buffer coefficients to the right channel
    localparam [8:0] DSP_FILTER_SEL_ADDR = 9'h006; // Address for selecting the band to write coefficients/attenuation factors to
    localparam [8:0] ENABLE_ADDR = 9'h007; // Enable address for the equalizer
    localparam [8:0] DSP_FILTER_WRITE_ADDR = 9'h010; // Address for writing filter coefficients to the DSP datapath
    localparam [8:0] DSP_ATTEN_FACTOR_WRITE_ADDR = 9'h020; // Address for writing attenuation factors to the DSP datapath
    localparam [8:0] SPI_CONV_CYCLES_CONFIG_ADDR = 9'h030; // Address for writing the number of CONV cycles to the SPI controllers
    localparam [8:0] SPI_DATA_WIDTH_WR_UPPER = 9'h040; // Upper bits of address for configuring the data width for SPI controllers (set bit 0 to 0 for ADC and 1 for DAC)
    localparam [8:0] UPPER_MASK = 9'h1F0; // Mask for extracting upper 5 bits of address
    localparam [31:0] DSP_NOT_DONE_SIGNAL = 32'h00010000; // Shared not done signal across all peripherals

    // Internal signals
    logic reset, CH_right;

    // Main Bus Signals
    logic wrMain, rdMain;
    logic [C_S_AXI_ADDR_WIDTH-1:0] wrAddrMain, rdAddrMain;
    logic [C_S_AXI_DATA_WIDTH-1:0] wrDataMain, rdDataMain;
    
    // Main supporter for interfacing with MicroBlaze
    Axi4LiteSupporter #(
        .C_S_AXI_ADDR_WIDTH(C_S_AXI_DATA_WIDTH), 
        .C_S_AXI_DATA_WIDTH(C_S_AXI_DATA_WIDTH)
    ) MainSupporter(
    // Simple Bus
    .wrAddr(wrAddrMain),
    .wrData(wrDataMain),
    .wr(wrMain),
    .rdAddr(rdAddrMain),
    .rdData(rdDataMain),
    .rd(rdMain),
    // Axi4Lite Bus
    .S_AXI_ACLK(S_AXI_ACLK),            // input
    .S_AXI_ARESETN(S_AXI_ARESETN),      // input
    .S_AXI_AWADDR(S_AXI_AWADDR),        // input    [C_S_AXI_ADDR_WIDTH-1:0]
    .S_AXI_AWVALID(S_AXI_AWVALID),      // input
    .S_AXI_AWREADY(S_AXI_AWREADY),      // output
    .S_AXI_WDATA(S_AXI_WDATA),          // input    [C_S_AXI_DATA_WIDTH-1:0]
    .S_AXI_WSTRB(S_AXI_WSTRB),          // input    [3:0]
    .S_AXI_WVALID(S_AXI_WVALID),        // input
    .S_AXI_WREADY(S_AXI_WREADY),        // output        
    .S_AXI_ARADDR(S_AXI_ARADDR),        // input    [C_S_AXI_ADDR_WIDTH-1:0]
    .S_AXI_ARVALID(S_AXI_ARVALID),      // input
    .S_AXI_ARREADY(S_AXI_ARREADY),      // output
    .S_AXI_RDATA(S_AXI_RDATA),          // output   [C_S_AXI_DATA_WIDTH-1:0]
    .S_AXI_RRESP(S_AXI_RRESP),          // output   [1:0]
    .S_AXI_RVALID(S_AXI_RVALID),        // output    
    .S_AXI_RREADY(S_AXI_RREADY),        // input
    .S_AXI_BRESP(S_AXI_BRESP),          // output   [1:0]
    .S_AXI_BVALID(S_AXI_BVALID),        // output
    .S_AXI_BREADY(S_AXI_BREADY)         // input
    );
    
    // ADC Bus Signals
    logic wrADC, rdADC, wrDoneADC, rdDoneADC;
    logic [C_S_AXI_ADDR_WIDTH-1:0] wrAddrADC, rdAddrADC;
    logic [C_S_AXI_DATA_WIDTH-1:0] wrDataADC, rdDataADC, sampleInD, sampleInQ, sampleOutD, sampleOutQ;
    
    // ADC Axi4Lite Bus
    logic AXI_AWVALID_ADC, AXI_AWREADY_ADC, AXI_WVALID_ADC, AXI_WREADY_ADC, AXI_ARVALID_ADC, AXI_ARREADY_ADC, AXI_RVALID_ADC, AXI_RREADY_ADC, AXI_BVALID_ADC, AXI_BREADY_ADC;
    logic [1:0] AXI_RRESP_ADC, AXI_BRESP_ADC;
    logic [3:0] AXI_WSTRB_ADC;
    logic [C_S_AXI_ADDR_WIDTH-1:0] AXI_AWADDR_ADC, AXI_ARADDR_ADC;
    logic [C_S_AXI_DATA_WIDTH-1:0] AXI_WDATA_ADC, AXI_RDATA_ADC;
    
    // Manager for interfacing with ADC
    Axi4LiteManager #(
        .C_M_AXI_ADDR_WIDTH(C_S_AXI_ADDR_WIDTH), 
        .C_M_AXI_DATA_WIDTH(C_S_AXI_DATA_WIDTH)
    ) ADCManager (
    // Simple Bus
    .wrAddr(wrAddrADC),
    .wrData(wrDataADC),
    .wr(wrADC),
    .wrDone(wrDoneADC),
    .rdAddr(rdAddrADC),
    .rdData(rdDataADC),
    .rd(rdADC),
    .rdDone(rdDoneADC),
    // Axi4Lite Bus
    .M_AXI_ACLK(S_AXI_ACLK),
    .M_AXI_ARESETN(S_AXI_ARESETN),
    .M_AXI_AWADDR(AXI_AWADDR_ADC),
    .M_AXI_AWVALID(AXI_AWVALID_ADC),
    .M_AXI_AWREADY(AXI_AWREADY_ADC),
    .M_AXI_WDATA(AXI_WDATA_ADC),
    .M_AXI_WSTRB(AXI_WSTRB_ADC),
    .M_AXI_WVALID(AXI_WVALID_ADC),
    .M_AXI_WREADY(AXI_WREADY_ADC),
    .M_AXI_ARADDR(AXI_ARADDR_ADC),
    .M_AXI_ARVALID(AXI_ARVALID_ADC),
    .M_AXI_ARREADY(AXI_ARREADY_ADC),
    .M_AXI_RDATA(AXI_RDATA_ADC),
    .M_AXI_RRESP(AXI_RRESP_ADC),
    .M_AXI_RVALID(AXI_RVALID_ADC),
    .M_AXI_RREADY(AXI_RREADY_ADC),
    .M_AXI_BRESP(AXI_BRESP_ADC),
    .M_AXI_BVALID(AXI_BVALID_ADC),
    .M_AXI_BREADY(AXI_BREADY_ADC)
    );
    
    // SPI controller for ADC
    Axi4Lite_spi_controller #(
        .C_S_AXI_ADDR_WIDTH(C_S_AXI_ADDR_WIDTH), 
        .C_S_AXI_DATA_WIDTH(C_S_AXI_DATA_WIDTH)
    ) ADCController(
    // Axi4Lite Bus
    .S_AXI_ACLK(S_AXI_ACLK),
    .S_AXI_ARESETN(S_AXI_ARESETN),
    .S_AXI_AWADDR(AXI_AWADDR_ADC),
    .S_AXI_AWVALID(AXI_AWVALID_ADC),
    .S_AXI_AWREADY(AXI_AWREADY_ADC),
    .S_AXI_WDATA(AXI_WDATA_ADC),
    .S_AXI_WSTRB(AXI_WSTRB_ADC),
    .S_AXI_WVALID(AXI_WVALID_ADC),
    .S_AXI_WREADY(AXI_WREADY_ADC),
    .S_AXI_ARADDR(AXI_ARADDR_ADC),
    .S_AXI_ARVALID(AXI_ARVALID_ADC),
    .S_AXI_ARREADY(AXI_ARREADY_ADC),
    .S_AXI_RDATA(AXI_RDATA_ADC),
    .S_AXI_RRESP(AXI_RRESP_ADC),
    .S_AXI_RVALID(AXI_RVALID_ADC),
    .S_AXI_RREADY(AXI_RREADY_ADC),
    .S_AXI_BRESP(AXI_BRESP_ADC),
    .S_AXI_BVALID(AXI_BVALID_ADC),
    .S_AXI_BREADY(AXI_BREADY_ADC),
    // SPI Bus
    .SDO(SDO_ADC),
    .SCK(SCK_ADC),
    .CONV(CONV_ADC),
    .SDI(SDI_ADC)
    );
    
    // DAC Bus Signals
    logic wrDAC, rdDAC, wrDoneDAC, rdDoneDAC;
    logic [C_S_AXI_ADDR_WIDTH-1:0] wrAddrDAC, rdAddrDAC;
    logic [C_S_AXI_DATA_WIDTH-1:0] wrDataDAC, rdDataDAC;
    
    // DAC Axi4Lite Bus
    logic AXI_AWVALID_DAC, AXI_AWREADY_DAC, AXI_WVALID_DAC, AXI_WREADY_DAC, AXI_ARVALID_DAC, AXI_ARREADY_DAC, AXI_RVALID_DAC, AXI_RREADY_DAC, AXI_BVALID_DAC, AXI_BREADY_DAC;
    logic [1:0] AXI_RRESP_DAC, AXI_BRESP_DAC;
    logic [3:0] AXI_WSTRB_DAC;
    logic [C_S_AXI_ADDR_WIDTH-1:0] AXI_AWADDR_DAC, AXI_ARADDR_DAC;
    logic [C_S_AXI_DATA_WIDTH-1:0] AXI_WDATA_DAC, AXI_RDATA_DAC;
    
    // Manager for interfacing with DAC
    Axi4LiteManager #(
        .C_M_AXI_ADDR_WIDTH(C_S_AXI_ADDR_WIDTH), 
        .C_M_AXI_DATA_WIDTH(C_S_AXI_DATA_WIDTH)
    ) DACManager (
    // Simple Bus
    .wrAddr(wrAddrDAC),
    .wrData(wrDataDAC),
    .wr(wrDAC),
    .wrDone(wrDoneDAC),
    .rdAddr(rdAddrDAC),
    .rdData(rdDataDAC),
    .rd(rdDAC),
    .rdDone(rdDoneDAC),
    // Axi4Lite Bus
    .M_AXI_ACLK(S_AXI_ACLK),
    .M_AXI_ARESETN(S_AXI_ARESETN),
    .M_AXI_AWADDR(AXI_AWADDR_DAC),
    .M_AXI_AWVALID(AXI_AWVALID_DAC),
    .M_AXI_AWREADY(AXI_AWREADY_DAC),
    .M_AXI_WDATA(AXI_WDATA_DAC),
    .M_AXI_WSTRB(AXI_WSTRB_DAC),
    .M_AXI_WVALID(AXI_WVALID_DAC),
    .M_AXI_WREADY(AXI_WREADY_DAC),
    .M_AXI_ARADDR(AXI_ARADDR_DAC),
    .M_AXI_ARVALID(AXI_ARVALID_DAC),
    .M_AXI_ARREADY(AXI_ARREADY_DAC),
    .M_AXI_RDATA(AXI_RDATA_DAC),
    .M_AXI_RRESP(AXI_RRESP_DAC),
    .M_AXI_RVALID(AXI_RVALID_DAC),
    .M_AXI_RREADY(AXI_RREADY_DAC),
    .M_AXI_BRESP(AXI_BRESP_DAC),
    .M_AXI_BVALID(AXI_BVALID_DAC),
    .M_AXI_BREADY(AXI_BREADY_DAC)
    );
    
    // SPI controller for DAC
    Axi4Lite_spi_controller #(
        .C_S_AXI_ADDR_WIDTH(C_S_AXI_ADDR_WIDTH), 
        .C_S_AXI_DATA_WIDTH(C_S_AXI_DATA_WIDTH)
    ) DACController(
    // Axi4Lite Bus
    .S_AXI_ACLK(S_AXI_ACLK),
    .S_AXI_ARESETN(S_AXI_ARESETN),
    .S_AXI_AWADDR(AXI_AWADDR_DAC),
    .S_AXI_AWVALID(AXI_AWVALID_DAC),
    .S_AXI_AWREADY(AXI_AWREADY_DAC),
    .S_AXI_WDATA(AXI_WDATA_DAC),
    .S_AXI_WSTRB(AXI_WSTRB_DAC),
    .S_AXI_WVALID(AXI_WVALID_DAC),
    .S_AXI_WREADY(AXI_WREADY_DAC),
    .S_AXI_ARADDR(AXI_ARADDR_DAC),
    .S_AXI_ARVALID(AXI_ARVALID_DAC),
    .S_AXI_ARREADY(AXI_ARREADY_DAC),
    .S_AXI_RDATA(AXI_RDATA_DAC),
    .S_AXI_RRESP(AXI_RRESP_DAC),
    .S_AXI_RVALID(AXI_RVALID_DAC),
    .S_AXI_RREADY(AXI_RREADY_DAC),
    .S_AXI_BRESP(AXI_BRESP_DAC),
    .S_AXI_BVALID(AXI_BVALID_DAC),
    .S_AXI_BREADY(AXI_BREADY_DAC),
    // SPI Bus
    .SDO(SDO_DAC),
    .SCK(SCK_DAC),
    .CONV(CONV_DAC),
    .SDI(SDI_DAC)
    );

    // DSP Bus Signals
    logic wrDSP, rdDSP, wrDoneDSP, rdDoneDSP, rsampleD, rsampleQ;
    logic [C_S_AXI_ADDR_WIDTH-1:0] wrAddrDSP, rdAddrDSP;
    logic [C_S_AXI_DATA_WIDTH-1:0] wrDataDSP, rdDataDSP;

    // DSP Axi4Lite Bus Signals
    logic AXI_AWVALID_DSP, AXI_AWREADY_DSP, AXI_WVALID_DSP, AXI_WREADY_DSP, AXI_ARVALID_DSP, AXI_ARREADY_DSP, AXI_RVALID_DSP, AXI_RREADY_DSP, AXI_BVALID_DSP, AXI_BREADY_DSP;
    logic [1:0] AXI_RRESP_DSP, AXI_BRESP_DSP;
    logic [3:0] AXI_WSTRB_DSP;
    logic [C_S_AXI_ADDR_WIDTH-1:0] AXI_AWADDR_DSP, AXI_ARADDR_DSP;
    logic [C_S_AXI_DATA_WIDTH-1:0] AXI_WDATA_DSP, AXI_RDATA_DSP;
    
    // Manager for interfacing with DSP datapath
    Axi4LiteManager #(
        .C_M_AXI_ADDR_WIDTH(C_S_AXI_ADDR_WIDTH), 
        .C_M_AXI_DATA_WIDTH(C_S_AXI_DATA_WIDTH)
    ) DSPManager (
    // Simple Bus
    .wrAddr(wrAddrDSP),
    .wrData(wrDataDSP),
    .wr(wrDSP),
    .wrDone(wrDoneDSP),
    .rdAddr(rdAddrDSP),
    .rdData(rdDataDSP),
    .rd(rdDSP),
    .rdDone(rdDoneDSP),
    // Axi4Lite Bus
    .M_AXI_ACLK(S_AXI_ACLK),
    .M_AXI_ARESETN(S_AXI_ARESETN),
    .M_AXI_AWADDR(AXI_AWADDR_DSP),
    .M_AXI_AWVALID(AXI_AWVALID_DSP),
    .M_AXI_AWREADY(AXI_AWREADY_DSP),
    .M_AXI_WDATA(AXI_WDATA_DSP),
    .M_AXI_WSTRB(AXI_WSTRB_DSP),
    .M_AXI_WVALID(AXI_WVALID_DSP),
    .M_AXI_WREADY(AXI_WREADY_DSP),
    .M_AXI_ARADDR(AXI_ARADDR_DSP),
    .M_AXI_ARVALID(AXI_ARVALID_DSP),
    .M_AXI_ARREADY(AXI_ARREADY_DSP),
    .M_AXI_RDATA(AXI_RDATA_DSP),
    .M_AXI_RRESP(AXI_RRESP_DSP),
    .M_AXI_RVALID(AXI_RVALID_DSP),
    .M_AXI_RREADY(AXI_RREADY_DSP),
    .M_AXI_BRESP(AXI_BRESP_DSP),
    .M_AXI_BVALID(AXI_BVALID_DSP),
    .M_AXI_BREADY(AXI_BREADY_DSP)
    );

    // DSP Datapath
    Axi4Lite_dsp_datapath #(
        .C_S_AXI_ADDR_WIDTH(C_S_AXI_ADDR_WIDTH),
        .C_S_AXI_DATA_WIDTH(C_S_AXI_DATA_WIDTH),
        .WORD_SIZE(RAM_WIDTH),
        .FILTER_SIZE(FILTER_TAPS)
    ) datapath1 (
        .S_AXI_ACLK(S_AXI_ACLK),
        .S_AXI_ARESETN(S_AXI_ARESETN),
        .S_AXI_AWADDR(AXI_AWADDR_DAC),
        .S_AXI_AWVALID(AXI_AWVALID_DAC),
        .S_AXI_AWREADY(AXI_AWREADY_DAC),
        .S_AXI_WDATA(AXI_WDATA_DAC),
        .S_AXI_WSTRB(AXI_WSTRB_DAC),
        .S_AXI_WVALID(AXI_WVALID_DAC),
        .S_AXI_WREADY(AXI_WREADY_DAC),
        .S_AXI_ARADDR(AXI_ARADDR_DAC),
        .S_AXI_ARVALID(AXI_ARVALID_DAC),
        .S_AXI_ARREADY(AXI_ARREADY_DAC),
        .S_AXI_RDATA(AXI_RDATA_DAC),
        .S_AXI_RRESP(AXI_RRESP_DAC),
        .S_AXI_RVALID(AXI_RVALID_DAC),
        .S_AXI_RREADY(AXI_RREADY_DAC),
        .S_AXI_BRESP(AXI_BRESP_DAC),
        .S_AXI_BVALID(AXI_BVALID_DAC),
        .S_AXI_BREADY(AXI_BREADY_DAC),
    );

    // Simple combinational logic
    assign reset = S_AXI_ARESETN || (wrMain && wrAddrMain == RESET_ADDR);

    // Sequential Logic
    always_ff @(posedge clk) begin
        if(reset) begin
            state <= RESET;
            sampleInQ <= 0;
            sampleOutQ <= 0;
            rsampleQ <= 0;
        end
        else begin
            state <= nextState;
            sampleInQ <= sampleInD;
            sampleOutQ <= sampleOutD;
            rsampleQ <= rsampleD;
        end
    end

    // FSM logic
    always_comb begin
        // Flip-Flop Inputs
        nextState = state;
        sampleInD = sampleInQ;
        sampleOutD = sampleOutQ;
        rsampleD = rsampleQ;

        // Write Signals
        wrDSP = 0;
        wrADC = 0;
        wrDAC = 0;
        wrAddrDSP = '0;
        wrAddrADC = '0;
        wrAddrDAC = '0;
        wrDataDSP = '0;
        wrDataADC = '0;
        wrDataDAC = '0;

        // Read Signals
        rdDSP = 0;
        rdADC = 0;
        rdDAC = 0;
        rdAddrDSP = '0;
        rdAddrADC = '0;
        rdAddrDAC = '0;
        rdDataDSP = '0;
        rdDataADC = '0;
        rdDataDAC = '0;
        case(state)
            RESET: begin
                wrAddrDSP = 9'h000;
                wrDSP = 1;
                if (wrDoneDSP) begin
                    wrDSP = 0;
                    nextState = INIT;
                end
            end
            INIT: begin
                if(wrMain) begin
                    case(wrAddrMain)
                        DSP_CHANNEL_SEL_ADDR: begin
                            // Select the channel to use
                            wrAddrDSP = wrAddrMain;
                            wrDataDSP = wrDataMain;
                            wrDSP = 1;
                        end
                        DSP_BUFFER_WRITE_ADDR: begin
                            // Write initial buffer values
                            wrAddrDSP = wrAddrMain;
                            wrDataDSP = wrDataMain;
                            wrDSP = 1;
                        end
                        DSP_BUFFER_WRITE_ADDR_RIGHT: begin
                            // Write filter coefficients
                            wrAddrDSP = wrAddrMain;
                            wrDataDSP = wrDataMain;
                            wrDSP = 1;
                        end
                        DSP_FILTER_SEL_ADDR: begin
                            // Choose which band to write filter coefficients to
                            wrAddrDSP = wrAddrMain;
                            wrDataDSP = wrDataMain;
                            wrDSP = 1;
                        end
                        DSP_FILTER_WRITE_ADDR: begin
                            // Write a filter coefficient to the selected band
                            wrAddrDSP = wrAddrMain;
                            wrDataDSP = wrDataMain;
                            wrDSP = 1;
                        end
                        SPI_CONV_CYCLES_CONFIG_ADDR: begin
                            // Select the number of clock cycles for each sample
                            wrAddrADC = 6'h0C;
                            wrDataADC = wrAddrMain;
                            wrADC = 1;
                            wrAddrDAC = 6'h0C;
                            wrDataDAC = wrDataMain;
                            wrDAC = 1;
                        end
                        ENABLE_ADDR: begin
                            // Enable the equalizer and move to EN state to prepare for sampling
                            wrAddrADC = 6'h04;
                            wrAddrDAC = 6'h04;
                            wrDataADC = wrDataMain;
                            wrDataDAC = wrDataMain;
                            wrADC = 1;
                            wrDAC = 1;
                            nextState = EN;
                        end
                        default: begin
                            if((wrAddrMain & UPPER_MASK) == SPI_DATA_WIDTH_WR_UPPER): begin
                                if(wrAddrMain[0]) begin
                                    // Update data width of DAC controller
                                    wrAddrDAC = 6'h08;
                                    wrDataDAC = wrDataMain;
                                    wrDAC = 1;
                                end
                                else begin
                                    // Update data width of ADC controller
                                    wrAddrADC = 6'h08;
                                    wrDataADC = wrDataMain;
                                    wrADC = 1;
                                end
                            end
                        end
                    endcase
                end 
            end
            WR_FILTER: begin
                // Only use if needed
            end
            WR_BUFFER: begin
                // Only use if needed
            end
            EN1: begin
                // Pull initial dummy samples before normal operation.
                // Step 1: Wait for CONV to be pulled low for the first time
                rdAddrADC = 6'h10;
                rdADC = 1;
                sampleInD = rdDataADC;
                if(sampleInQ == NOT_DONE_SIGNAL) begin
                    nextState = EN2;
                end
            end
            EN2: begin
                rdAddrADC = 6'h10;
                rdADC = 1;
                sampleInD = rdDataADC;
                if(sampleInQ != NOT_DONE_SIGNAL) begin
                    nextState = EN3;
                end
            end
            EN3: begin
                
            end
            SAMPLE: begin
                // Write the current sample to the DAC and sample from the ADC, then write the new sample to the DSP datapath
                wrAddrDSP = DSP_CONVOLUTION_ADDR_RIGHT;
                wrDataDSP = sampleInQ;
                wrDSP = 1;
                nextState = POLL_DSP;
            end
            POLL_DSP: begin
                // Wait for convolution to complete, then write the output to the DAC once finished
                rdAddrDSP = 
                rdDSP = 1;
                sampleOutD = rdDataDSP;
                if(sampleOutQ != NOT_DONE_SIGNAL) begin
                    wrAddrDAC = 6'h10;
                    wrDataDAC = sampleOutQ; // TODO: Modify this to represent an actual data write to the DAC controller
                    wrDAC = 1;
                    nextState = POLL_SPI;
                end
            end
            POLL_SPI: begin
                // Wait for a new valid sample from the ADC
                rdAddrADC = 6'h10;
                rdADC = 1;
                sampleInD = rdDataADC;
                if (sampleInD != NOT_DONE_SIGNAL) begin
                    
                end
            end
            default: begin
                nextState = RESET;
            end
        endcase
    end 

endmodule
