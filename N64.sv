//============================================================================
//  N64 for MiSTer
//  Copyright (C) 2023 Robert Peip
//
//  This program is free software; you can redistribute it and/or modify it
//  under the terms of the GNU General Public License as published by the Free
//  Software Foundation; either version 2 of the License, or (at your option)
//  any later version.
//
//  This program is distributed in the hope that it will be useful, but WITHOUT
//  ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
//  FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License for
//  more details.
//
//  You should have received a copy of the GNU General Public License along
//  with this program; if not, write to the Free Software Foundation, Inc.,
//  51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
//============================================================================

module emu
(
	`include "sys/emu_ports.vh"
);

assign HDMI_FREEZE = 0;
assign HDMI_BLACKOUT = 0;
assign HDMI_BOB_DEINT = 0;

assign AUDIO_S   = 1;
assign AUDIO_MIX = status[8:7];

assign LED_USER  = cartN64_download | cartGB_download | cartDD_download |
                   cartDDIpl_download | cartDDIplData_download | bk_pending;
assign LED_DISK  = 0;
assign LED_POWER = 0;
assign VGA_SCALER= 0;

assign ADC_BUS  = 'Z;

assign {UART_RTS, UART_TXD, UART_DTR} = 0;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;
`ifndef MISTER_DE25
assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;
`endif

assign FB_BASE    = video_FB_base;
assign FB_EN      = video_FB_en;
assign FB_FORMAT  = 5'b00110;
assign FB_WIDTH   = {2'd0, video_FB_sizeX};
assign FB_HEIGHT  = {2'd0, video_FB_sizeY};
assign FB_STRIDE  = 14'd4096;
assign FB_FORCE_BLANK = 0;

///////////////////////  CLOCK/RESET  ///////////////////////////////////

wire clk_1x;
wire clk_93;
wire clk_2x;
wire clk_vid;
wire pll_locked;

`ifdef MISTER_DE25
wire clk_sdram;  // pll's phase-shifted output; rtl/sdram.sv's de25_sdram_clk drives SDRAM_CLK from it
wire pll2_locked_ntsc, pll2_locked_pal, pll2_locked_mpal;
wire pll_iopll_rst;   // the core IOPLL's reset: pll2's NTSC PLL is cascaded from clk_1x
wire [1:0] pll2_region;  // status's region, assigned below its declaration

pll pll
(
	.refclk(CLK_50M),
	.rst(0),
	.outclk_0(clk_1x),
	.outclk_1(clk_93),
	.outclk_2(clk_2x),
	.outclk_3(clk_sdram),
	.locked(pll_locked),
	.iopll_rst(pll_iopll_rst)
);

pll2 pll2
(
	.refclk(PLL_REFCLK),
	.rst(PLL_REFRST),
	.clk_fab(CLK_50M),
	.casc_ref(clk_1x),
	.casc_rst(pll_iopll_rst),
	.casc_permit(pll_locked),
	.region(pll2_region),
	.outclk_0(clk_vid),
	.locked_ntsc(pll2_locked_ntsc),
	.locked_pal(pll2_locked_pal),
	.locked_mpal(pll2_locked_mpal)
);

// Any of the four PLLs unlocked, two flops into clk_1x; it feeds n64top's pll_unlocked (error bit 31).
reg [1:0] pll_unlocked_sr = 2'b11;
always @(posedge clk_1x)
	pll_unlocked_sr <= {pll_unlocked_sr[0], ~(pll_locked & pll2_locked_ntsc & pll2_locked_pal & pll2_locked_mpal)};
wire pll_unlocked = pll_unlocked_sr[1];
`else
pll pll
(
	.refclk(CLK_50M),
	.rst(0),
	.outclk_0(clk_1x),
	.outclk_1(clk_93),
	.outclk_2(clk_2x),
	.outclk_3(SDRAM_CLK),
   .locked(pll_locked)
);

pll2 pll2
(
	.refclk(CLK_50M),
	.rst(0),
	.outclk_0(clk_vid),
   .reconfig_to_pll(reconfig_to_pll),
	.reconfig_from_pll(reconfig_from_pll)
);

wire [63:0] reconfig_to_pll;
wire [63:0] reconfig_from_pll;

wire        cfg_waitrequest;
reg         cfg_write;
reg   [5:0] cfg_address;
reg  [31:0] cfg_data;

pll_cfg_small pll_cfg_small
(
	.mgmt_clk(CLK_50M),
	.mgmt_reset(0),
	.mgmt_waitrequest(cfg_waitrequest),
	.mgmt_write(cfg_write),
	.mgmt_address(cfg_address),
	.mgmt_writedata(cfg_data),
	.reconfig_to_pll(reconfig_to_pll),
	.reconfig_from_pll(reconfig_from_pll)
);

localparam [31:0] VCLK_DSM_NTSC = 32'd3275888692; // 48.6818181818 MHz
localparam [31:0] VCLK_DSM_PAL  = 32'd4029432661; // 49.6565300000 MHz
localparam [31:0] VCLK_DSM_MPAL = 32'd3234530860; // 48.6283216783 MHz

always @(posedge CLK_50M) begin : cfg_block
	reg [1:0] regiond = 0, regiond2 = 0;
	reg [2:0] state = 0;

	regiond  <= region;
	regiond2 <= regiond;

	cfg_write <= 0;
	if(regiond2 != regiond) state <= 1;

	if(!cfg_waitrequest) begin
		if(state) state<=state+1'd1;
		case(state)
			1: begin
					cfg_address <= 0;
					cfg_data <= 0;
					cfg_write <= 1;
				end
			3: begin
					cfg_address <= 7;
					case(regiond2)
						2'b01:   cfg_data <= VCLK_DSM_PAL;
						2'b10:   cfg_data <= VCLK_DSM_MPAL;
						default: cfg_data <= VCLK_DSM_NTSC;
					endcase
					cfg_write <= 1;
				end
			5: begin
					cfg_address <= 2;
					cfg_data <= 0;
					cfg_write <= 1;
				end
		endcase
	end
end
`endif

wire reset_or = RESET | buttons[1] | status[0];

////////////////////////////  HPS I/O  //////////////////////////////////

// Status Bit Map: (0..31 => "O", 32..63 => "o")
// 0         1         2         3          4         5         6          7         8         9
// 01234567890123456789012345678901 23456789012345678901234567890123 45678901234567890123456789012345
// todo
// 

`include "build_id.v"
parameter CONF_STR = {
`ifdef MISTER_DE25
	"N64;", `SYS_LW_CAPS "SS3C000000:1000000;",
`else
	"N64;SS3C000000:1000000;",
`endif
   "FS1,N64z64n64v64,Load,32000000;",
	"F3,NDDndd,Load 64DD Disk,36000000;",
   "F4,N64z64n64v64binrom,Load 64DD IPL,30C00000;",
	"F2,GBCGB ,Load GB-Transfer;",
   "-;",
`ifdef MISTER_DE25
`ifdef N64_DE25_MEMTEST
`ifdef N64_DE25_CONSOLESI
   "-,Test H: console speed on;",
   "O[108],Drawing Speed,Console,Fast;",
`elsif N64_DE25_CONSOLERDP
   "-,Test E: console drawing speed;",
   "O[108],Drawing Speed,Console,Fast;",
`elsif N64_DE25_CONSOLEADD
   "-,Test D: console CPU and ADD;",
`elsif N64_DE25_CONSOLECPU
   "-,Test C: console CPU;",
`elsif N64_DE25_CONSOLEWAITS
   "-,Memory test B: console waits;",
`else
   "-,Memory test A: old waits;",
`endif
   "-;",
`endif
`endif
`ifndef MISTER_DE25
   "C,Cheats;",
   "O[103],Cheats Enabled,Yes,No;",
   "-;",
`endif
	"R[40],Reload Backup RAM;",
	"R[41],Save Backup RAM;",
	"O[42],Autosave,On,Off;",
   //"-;",
	//"O[46],Savestates to SDCard,On,Off;",
	//"O[3],Autoincrement Slot,Off,On;",
	//"O[39:38],Savestate Slot,1,2,3,4;",
	//"RH,Save state (Alt-F1);",
	//"RI,Restore state (F1);",
	"-;",
   "O[51:49],Pad 1 Type,N64Pad,None,ControllerPak,RumblePak,SNAC,TransferPak,Keyboard,Mouse;",
   "O[54:52],Pad 2 Type,N64Pad,None,ControllerPak,RumblePak,SNAC,Unavailable,Keyboard,Mouse;",
   "O[57:55],Pad 3 Type,N64Pad,None,ControllerPak,RumblePak,SNAC,Unavailable,Keyboard,Mouse;",
   "O[60:58],Pad 4 Type,N64Pad,None,ControllerPak,RumblePak,SNAC,Unavailable,Keyboard,Mouse;",
   "O[92],Swap Analog<->DPAD,Off,On;",
   "O[86:84],Mouse for P1,Off,Buttons ABZ,Buttons ZAB,Buttons ZBA;",
   "O[62:61],Dual Controller,Off,P1->P2,P1->P3;",
   "O[63],Analog Stick Swap,Off,On;",
	"-;",
   
   "P1,Video & Audio;",
   "P1O[8:7],Stereo Mix,None,25%,50%,100%;",
   "P1O[82],Fixed Video Blanks,On,Off;",
   "D0P1O[45:44],Crop Vertical,None,8,12;",
   "P1O[48:47],Aspect ratio,Original,Full Screen,[ARC1],[ARC2];",
   "P1-;",
   "P1O[105],Video Out,Original(VI),Clean HDMI;",
   "D1P1O[104],VI Colorbits,Original(21),24;",
   "D1P1O[32],VI Bilinear,Original,Off;",
   "D1P1O[89],VI Deblur,Original,On;",
   "D1P1O[33],VI Gamma,Original,Off;",
   "D1P1O[88:87],VI Dedither,Original,Off,Force;",
   "D1P1O[35],VI Antialias,Original,Off;",
   "D1P1O[36],VI Divot,Original,Off;",
   "D1P1O[37],VI Noisedither,Original,Off;",
   "P1-;",
   "P1O[30],Texture Filter,Original,Off;",
   "P1O[31],Dithering,Original,Off;",
   "P1O[34],LOD Textures,Original,Off;",
   "P1-;",
   "P1O[2],Error Overlay,Off,On;",
   "P1O[28],FPS Overlay,Off,On;",
   
   "P2,System settings;",
	"P2-;",
   "P2-,From N64-database;",
	"P2O[64],Auto Detect,On,Off;",
   "P2O[90],Patch games,Yes(Auto),Off;",
   "P2O[70],RAM size,8MByte,4MByte;",
   "P2O[80:79],System Type,NTSC,PAL,MPAL;",
	"P2O[68:65],CIC,6101,6102,7101,7102,6103,7103,6105,7105,6106,7106,8303,8401,5167,DDUS,5101;",
   "P2O[81],Auto Setup Pak Type,On,Off;",
   "P2O[71],ControllerPak,Off,On;",
   "P2O[72],RumblePak,Off,On;",
   "P2O[73],TransferPak,Off,On;",
   "P2O[74],RTC,Off,On;",
   "P2O[77:75],Save Type,None,EEPROM4,EEPROM16,SRAM32,SRAM96,Flash;",
   
   "P3,Debug settings;",
   "P3O[83],Fast RAM access,Off,On;",
   "P3O[106],Fast ROM access,Off,On;",
   "P3O[93],Instr Cache,On,Off;",
   "P3O[43],Data Cache,On,Off;",
   "P3O[100],Data Cache from TLB,On,Off;",
   "P3O[29],Data FORCE WB,Off,On;",
   "P3O[99],DTLB Mini Cache,On,Off;",
   //"P3O[97:94],iTLB Random Miss,Off,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15;",
   "P3O[27:24],Cache Delay,0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15;",
   "P3O[23:20],DDR3 Delay,0,16,24,32,40,48,56,64,72,80,88,96,104,112;",
   "P3O[98],RDRAM Calib Waittime,On,Off;",
   "P3O[11],Write Bit 9,On,Off;",
   "P3O[12],Read Bit 9,On,Off;",
   "P3O[13],Wait Bit 9,On,Off;",
   "P3O[14],Write Z,On,Off;",
   "P3O[15],Read Z,On,Off;",
   "P3O[1],Swap Interlaced,Off,On;",
   "P3O[101],AI processing,On,Off;",
   "P3O[102],AI IRQ,On,Off;",
   "P3O[91],SNAC Compare,Off,On;",
   "-;",
   
	"R0,Reset;",
   "J1,A,B,Start,L,R,Z,C Up,C Right,C Down,C Left,Softreset;",
	"jn,A,B,Start,L,R,Z,C Up,C Right,C Down,C Left;",
	"I,",
	"Load=DPAD Up|Save=Down|Slot=L+R,",
	"Active Slot 1,",
	"Active Slot 2,",
	"Active Slot 3,",
	"Active Slot 4,",
	"Save to state 1,",
	"Restore state 1,",
	"Save to state 2,",
	"Restore state 2,",
	"Save to state 3,",
	"Restore state 3,",
	"Save to state 4,",
	"Restore state 4;",
	"V,v",`BUILD_DATE
};

wire  [1:0] buttons;
wire [127:0] status;
`ifdef MISTER_DE25
// the DE10's region (NTSC 0, PAL 1, MPAL 2), as its cfg_block reads it
assign pll2_region = status[80:79];
`endif
wire        forced_scandoubler;

localparam [1:0] REGION_NTSC = 2'b00;
localparam [1:0] REGION_PAL  = 2'b01;
localparam [1:0] REGION_MPAL = 2'b10;
wire       [1:0] region      = status[80:79];

wire [19:0] joy;
wire [19:0] joy_unmod;
wire [19:0] joy2;
wire [19:0] joy3;
wire [19:0] joy4;

wire [15:0] joystick_analog_l0;
wire [15:0] joystick_analog_l1;
wire [15:0] joystick_analog_l2;
wire [15:0] joystick_analog_l3;

wire [24:0] mouse;

wire [10:0] ps2_key;
wire [2:0]  ps2_kbd_led_status;
wire [2:0]  ps2_kbd_led_use = 3'b011;

wire        fixed_blanks_off = status[82];
wire        clean_hdmi = status[105];
wire        video_FB_en;

wire [127:0] status_in = {status[127:40],ss_slot,status[37:0]};
wire [15:0] status_menumask = {14'd0, clean_hdmi, fixed_blanks_off};

wire DIRECT_VIDEO;

wire        ioctl_download;
reg         ioctl_download_1;
wire [26:0] ioctl_addr;
wire [15:0] ioctl_dout;
wire        ioctl_wr;
wire  [7:0] ioctl_index;
reg         ioctl_wait = 0;

reg [7:0] info_index;
reg info_req;

wire  [8:0] sd_lba;
wire        sd_rd;
wire        sd_wr;
wire        sd_ack;
wire  [7:0] sd_buff_addr;
wire [15:0] sd_buff_dout;
wire [15:0] sd_buff_din;
wire        sd_buff_wr;
wire        img_mounted;
wire        img_readonly;
wire [31:0] img_size;

wire [3:0] rumble;
wire [64:0] RTC;

`ifdef MISTER_DE25
hps_io #(.CONF_STR(CONF_STR), .CONF_STR_BRAM(1), .WIDE(1)) hps_io
`else
hps_io #(.CONF_STR(CONF_STR), .WIDE(1)) hps_io
`endif
(
	.clk_sys(clk_1x),
	.HPS_BUS(HPS_BUS),
	.EXT_BUS(),

	.buttons(buttons),
	.forced_scandoubler(forced_scandoubler),

   .ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.ioctl_wr(ioctl_wr),
	.ioctl_download(ioctl_download),
	.ioctl_index(ioctl_index),
	.ioctl_wait(ioctl_wait),

   .joystick_0(joy_unmod),
	.joystick_1(joy2),
	.joystick_2(joy3),
	.joystick_3(joy4),
	.ps2_key(ps2_key),
	.ps2_kbd_led_status(ps2_kbd_led_status),
	.ps2_kbd_led_use(ps2_kbd_led_use),

	.status(status),
	.status_in(status_in),
	//.status_set(statusUpdate),
	.status_set(0),
	.status_menumask(status_menumask),
	.info_req(info_req),
	.info(info_index),
   
   .joystick_l_analog_0(joystick_analog_l0), 
   .joystick_l_analog_1(joystick_analog_l1),
   .joystick_l_analog_2(joystick_analog_l2),
   .joystick_l_analog_3(joystick_analog_l3),
   
   .joystick_0_rumble(rumble[0] ? 16'hFFFF : 16'h0000),
   .joystick_1_rumble(rumble[1] ? 16'hFFFF : 16'h0000),
   .joystick_2_rumble(rumble[2] ? 16'hFFFF : 16'h0000),
   .joystick_3_rumble(rumble[3] ? 16'hFFFF : 16'h0000),
   
   .ps2_mouse(mouse),
   
   .sd_lba('{sd_lba}),
	.sd_rd(sd_rd),
	.sd_wr(sd_wr),
	.sd_ack(sd_ack),
	.sd_buff_addr(sd_buff_addr),
	.sd_buff_dout(sd_buff_dout),
	.sd_buff_din('{sd_buff_din}),
	.sd_buff_wr(sd_buff_wr),

	.img_mounted(img_mounted),
	.img_readonly(img_readonly),
	.img_size(img_size),

	.RTC(RTC),
   
   .direct_video(DIRECT_VIDEO)
);

assign joy = joy_unmod; //joy_unmod[14] ? 20'b0 : joy_unmod;

////////////////////////////  PIFROM download  ///////////////////////////////////

reg [10:0] pifrom_wraddress;
reg [31:0] pifrom_wrdata;   
reg        pifrom_wren;   
reg        pifrom_download;


always @(posedge clk_1x) begin

   pifrom_download   <= ioctl_download & (ioctl_index[5:0] == 0)
                                      & (ioctl_index[7:6] != 2'b11);

	pifrom_wren <= 0;
	if(pifrom_download) begin
      if (ioctl_wr) begin
         if(~ioctl_addr[1]) begin
            pifrom_wrdata[31:24] <= ioctl_dout[7:0];
            pifrom_wrdata[23:16] <= ioctl_dout[15:8];
            pifrom_wraddress    <= {ioctl_index[7:6], ioctl_addr[10:2]};
         end else begin
            pifrom_wrdata[15:8] <= ioctl_dout[7:0];
            pifrom_wrdata[7:0]  <= ioctl_dout[15:8];
            pifrom_wren          <= 1;
         end
      end
	end
   
end

////////////////////////////  ROM download  ///////////////////////////////////

reg [26:0] romcopy_size = 0;
reg        romcopy_start = 0;

reg [26:0] ramdownload_wraddr;
reg [31:0] ramdownload_wrdata;
reg        ramdownload_wr;
wire       ramdownload_ready;
reg        cartN64_download;
reg        cartGB_download;
reg        cartDD_download;
reg        cartDDIpl_download;
reg        cartDDIplData_download;
reg        cart_loaded = 0;
reg        ddDisk_loaded = 0;
reg        ddIpl_loaded = 0;
reg        ioctl_got_wr = 0;
// hps_io ends a download with no word at the address set + 2 (Template 7768007); ioctl_size is a3139ec's value
wire [26:0] ioctl_size = ioctl_got_wr ? ioctl_addr : ioctl_addr - 27'd2;

localparam CARTN64_START = 16777216;
localparam CARTGB_START  = 8388608;
localparam [26:0] N64DD_IPL_SIZE = 27'd4194304;

always @(posedge clk_1x) begin

   cartN64_download     <= ioctl_download & (ioctl_index[5:0] == 1);
   cartGB_download      <= ioctl_download & (ioctl_index[5:0] == 2);
   cartDD_download      <= ioctl_download & (ioctl_index[5:0] == 3);
   cartDDIpl_download   <= ioctl_download & (ioctl_index[5:0] == 4);
   cartDDIplData_download <= ioctl_download & (ioctl_index[5:0] == 5);
   
   ioctl_download_1 <= ioctl_download;
   if (ioctl_download & ~ioctl_download_1) ioctl_got_wr <= 0;
   if (ioctl_wr) ioctl_got_wr <= 1;

   romcopy_start <= 0;
`ifdef MISTER_DE25
   if(ramdownload_ready) ioctl_wait <= 0;  // held from the GB write request until SDRAM channel 2 has taken it
`else
   ioctl_wait <= 0;
`endif
   ramdownload_wr <= 0;

   if (cartN64_download) begin
      cart_loaded <= 0;
   end
   if (cartDD_download) begin
      ddDisk_loaded <= 0;
   end
   if (cartDDIpl_download) begin
      cart_loaded  <= 0;
      ddIpl_loaded <= 0;
   end
   if (cartDDIplData_download) begin
      ddIpl_loaded <= 0;
   end

   if (~ioctl_download && ioctl_download_1 && ioctl_index[5:0] == 1) begin
      romcopy_size    <= ioctl_size;
      romcopy_start   <= 1;
      cart_loaded     <= |ioctl_size;
   end
   if (~ioctl_download && ioctl_download_1 && ioctl_index[5:0] == 3) begin
      ddDisk_loaded <= |ioctl_size;
   end
   if (~ioctl_download && ioctl_download_1 && ioctl_index[5:0] == 4) begin
      romcopy_size  <= N64DD_IPL_SIZE;
      romcopy_start <= 1;
      cart_loaded   <= 1;
      ddIpl_loaded  <= 1;
   end
   if (~ioctl_download && ioctl_download_1 && ioctl_index[5:0] == 5) begin
      ddIpl_loaded <= |ioctl_size;
   end

	if(cartGB_download) begin
      if (ioctl_wr) begin
         if(~ioctl_addr[1]) begin
            ramdownload_wrdata[15:0] <= ioctl_dout;
            ramdownload_wraddr       <= ioctl_addr[26:0] + CARTGB_START[26:0];                                  
         end else begin
            ramdownload_wrdata[31:16] <= ioctl_dout;
            ramdownload_wr            <= 1;
            ioctl_wait                <= 1;
         end
      end
`ifndef MISTER_DE25
      if(ramdownload_ready) ioctl_wait <= 0;
`endif
	end
   
end

// Pop OSD menu if no rom has been loaded automatically
assign BUTTONS[0] = osd_btn;
assign BUTTONS[1] = 0;

reg osd_btn = 0;
`ifdef MISTER_DE25
integer timeout = 0;  // osd_block's, at module scope (an initial value in an always block is re-applied)
`endif
always @(posedge clk_1x) begin : osd_block
`ifndef MISTER_DE25
	integer timeout = 0;
`endif

	if(!RESET) begin
		osd_btn <= 0;
		if(timeout < 150000000) begin
			timeout <= timeout + 1;
			if (timeout > 140000000)
				osd_btn <= ~cart_loaded;
		end
	end
end

////////////////////////////  SDRAM  ///////////////////////////////////

wire        sdram_ena;
wire        sdram_rnw;
wire [26:0] sdram_Adr;
wire  [3:0] sdram_be;
wire [31:0] sdram_dataWrite;
wire        sdram_done;  
wire        sdram_reqprocessed;  
wire [31:0] sdram_dataRead;

sdram sdram
(
	.*,
	.init(~pll_locked),
	.clk(clk_1x),

	.ch1_addr(sdram_Adr),
	.ch1_din(sdram_dataWrite),
	.ch1_dout(sdram_dataRead),
	.ch1_req(sdram_ena),
	.ch1_rnw(sdram_rnw),
	.ch1_be(sdram_be),
	.ch1_ready(sdram_done),
	.ch1_reqprocessed(sdram_reqprocessed),

	.ch2_addr (ramdownload_wraddr),
	.ch2_din  (ramdownload_wrdata),
	.ch2_dout (),
	.ch2_req  (ramdownload_wr),
	.ch2_rnw  (1'b0),
	.ch2_ready(ramdownload_ready),

	.ch3_addr(27'b0),
	.ch3_din(16'b0),
	.ch3_dout(),
	.ch3_req(1'b0),
	.ch3_rnw(1'b1),
	.ch3_ready()
);

///////////////////////////  SAVESTATE  /////////////////////////////////

wire [1:0] ss_slot;
wire [7:0] ss_info;
wire ss_save, ss_load, ss_info_req;
wire statusUpdate;

savestate_ui savestate_ui
(
	.clk            (clk_1x        ),
	.ps2_key        (ps2_key[10:0] ),
	.allow_ss       (cart_loaded   ),
	//.joySS          (joy_unmod[14] ),
	.joySS          (0             ),
	.joyRight       (joy_unmod[0]  ),
	.joyLeft        (joy_unmod[1]  ),
	.joyDown        (joy_unmod[2]  ),
	.joyUp          (joy_unmod[3]  ),
	.joyRewind      (0             ),
	.rewindEnable   (0             ), 
	.status_slot    (status[39:38] ),
	.autoincslot    (status[3]     ),
	.OSD_saveload   (status[18:17] ),
	.ss_save        (ss_save       ),
	.ss_load        (ss_load       ),
	.ss_info_req    (info_req      ),
	.ss_info        (info_index    ),
	.statusUpdate   (statusUpdate  ),
	.selected_slot  (ss_slot       )
);
defparam savestate_ui.INFO_TIMEOUT_BITS = 25;

///////////////////////// SAVE/LOAD  /////////////////////////////

wire  bk_pending;

wire bk_load     = status[40] | (cartN64_download & img_mounted);
wire bk_save     = status[41] | (OSD_STATUS & ~OSD_STATUS_1 & ~status[42]);

reg use_img;
reg OSD_STATUS_1 = 0;

always @(posedge clk_1x) begin
	reg old_downloading;
   
   OSD_STATUS_1 <= OSD_STATUS;

	old_downloading <= cartN64_download;
	if(~old_downloading & cartN64_download) use_img <= 0;

	if(img_mounted && img_size && !img_readonly) begin
		use_img <= 1;
	end
end

////////////////////////////  SYSTEM  ///////////////////////////////////

wire HBlank;
wire VBlank;
wire Interlaced;
wire [31:0] video_FB_base;
wire [9:0] video_FB_sizeX;
wire [9:0] video_FB_sizeY;
wire video_blockVIFB;
wire video_ce;

`ifdef MISTER_DE25
// No user port, so no SNAC: n64top's SNAC side declared before its use, answered as a pad that is not there.
wire       snac, command_start, toPad_ena;
wire [1:0] command_padindex;
wire [5:0] command_sendCnt, command_receiveCnt;
wire [7:0] toPad_data;
wire       toPad_ready = 1'b1, toPIF_timeout = 1'b1, toPIF_ena = 1'b0;
wire [7:0] toPIF_data = 8'd0;
`endif

assign DDRAM_CLK = clk_2x;
//assign DDRAM_CLK = clk_1x;

`ifdef MISTER_DE25
// The core's DDR master (dds_*). With DDRAM2: RDRAM and the read-behind word on DDRAM2 (B), the rest on DDRAM (A).
wire        dds_busy, dds_dout_ready, dds_rd, dds_we;
wire  [7:0] dds_burstcnt, dds_be;
wire [28:0] dds_addr;
wire [63:0] dds_dout, dds_din;
`ifdef MISTER_DE25_DDRAM2
wire        dda_busy, dda_dout_ready, dda_rd, dda_we;
wire  [7:0] dda_burstcnt, dda_be;
wire [28:0] dda_addr;
wire [63:0] dda_dout, dda_din;
// rst: the shell's RESET, never the core's (de25/SPEC.md 2.3): every owed word still comes, as DDR3Mux needs.
reg [1:0] dds_rst = 2'b11;
always @(posedge clk_2x) dds_rst <= {dds_rst[0], RESET};
de25_ddram_split #(.A_LO(29'h0618_0000), .A_HI(29'h0800_0000)) ddr_split
(
   .clk(clk_2x), .rst(dds_rst[1]),
   .m_addr(dds_addr), .m_burstcnt(dds_burstcnt), .m_busy(dds_busy), .m_dout(dds_dout),
   .m_dout_ready(dds_dout_ready), .m_rd(dds_rd), .m_din(dds_din), .m_be(dds_be), .m_we(dds_we),
   .a_addr(dda_addr), .a_burstcnt(dda_burstcnt), .a_busy(dda_busy), .a_dout(dda_dout),
   .a_dout_ready(dda_dout_ready), .a_rd(dda_rd), .a_din(dda_din), .a_be(dda_be), .a_we(dda_we),
   .b_addr(DDRAM2_ADDR), .b_burstcnt(DDRAM2_BURSTCNT), .b_busy(DDRAM2_BUSY), .b_dout(DDRAM2_DOUT),
   .b_dout_ready(DDRAM2_DOUT_READY), .b_rd(DDRAM2_RD), .b_din(DDRAM2_DIN), .b_be(DDRAM2_BE), .b_we(DDRAM2_WE)
);
assign DDRAM2_CLK = clk_2x;
`ifdef N64_DE25_NO_APOST
assign DDRAM_ADDR = dda_addr;  assign DDRAM_BURSTCNT = dda_burstcnt; assign DDRAM_RD = dda_rd;
assign DDRAM_DIN = dda_din;    assign DDRAM_BE = dda_be;             assign DDRAM_WE = dda_we;
assign dda_busy = DDRAM_BUSY;  assign dda_dout = DDRAM_DOUT;         assign dda_dout_ready = DDRAM_DOUT_READY;
`else
// Port A's writes posted (de25/SPEC.md 2.3), so a write held behind the scaler does not hold DDRAM2's traffic.
n64_ddr_apost ddr_apost
(
   .clk(clk_2x),
   .s_addr(dda_addr), .s_burstcnt(dda_burstcnt), .s_busy(dda_busy), .s_dout(dda_dout),
   .s_dout_ready(dda_dout_ready), .s_rd(dda_rd), .s_din(dda_din), .s_be(dda_be), .s_we(dda_we),
   .m_addr(DDRAM_ADDR), .m_burstcnt(DDRAM_BURSTCNT), .m_busy(DDRAM_BUSY), .m_dout(DDRAM_DOUT),
   .m_dout_ready(DDRAM_DOUT_READY), .m_rd(DDRAM_RD), .m_din(DDRAM_DIN), .m_be(DDRAM_BE), .m_we(DDRAM_WE)
);
`endif
`else
assign DDRAM_ADDR = dds_addr;  assign DDRAM_BURSTCNT = dds_burstcnt; assign DDRAM_RD = dds_rd;
assign DDRAM_DIN = dds_din;    assign DDRAM_BE = dds_be;             assign DDRAM_WE = dds_we;
assign dds_busy = DDRAM_BUSY;  assign dds_dout = DDRAM_DOUT;         assign dds_dout_ready = DDRAM_DOUT_READY;
`endif
`endif

`ifdef MISTER_DE25
`ifdef N64_DE25_DBGSTAT
// The debug overlay's shell-side bits (n64top gDbg1); the word's layout is in de25/ROUTEA-NOTES.md.
localparam [1:0] N64_DBGSTAT = 2'd3;
`ifdef MISTER_DE25_DDRAM2
wire [7:0] n64_dbg_ext = {1'b0, DDRAM_BUSY, DDRAM2_BUSY, dda_busy, dds_busy, RESET, ~pll_unlocked, cart_loaded};
`else
wire [7:0] n64_dbg_ext = {1'b0, DDRAM_BUSY, 2'b00, dds_busy, RESET, ~pll_unlocked, cart_loaded};
`endif
`else
localparam [1:0] N64_DBGSTAT = 2'd2;  // '0', the generic's default
wire [7:0] n64_dbg_ext = 8'd0;
`endif
`ifdef N64_DE25_CONSOLEWAITS
localparam [1:0] N64_CONSOLEWAITS = 2'd3;
`else
localparam [1:0] N64_CONSOLEWAITS = 2'd2;  // '0', the generic's default
`endif
`ifdef N64_DE25_CONSOLECPU
localparam [1:0] N64_CONSOLECPU = 2'd3;
`else
localparam [1:0] N64_CONSOLECPU = 2'd2;
`endif
`ifdef N64_DE25_CONSOLEADD
localparam [1:0] N64_CONSOLEADD = 2'd3;
`else
localparam [1:0] N64_CONSOLEADD = 2'd2;
`endif
`ifdef N64_DE25_CONSOLERDP
localparam [1:0] N64_CONSOLERDP = 2'd3;
`else
localparam [1:0] N64_CONSOLERDP = 2'd2;
`endif
`ifdef N64_DE25_CONSOLESI
localparam [1:0] N64_CONSOLESI = 2'd3;
`else
localparam [1:0] N64_CONSOLESI = 2'd2;
`endif
`endif

n64top 
#(
`ifdef MISTER_DE25
   .DE25_DBGSTAT(N64_DBGSTAT),
   .DE25_CONSOLEWAITS(N64_CONSOLEWAITS),
   .DE25_CONSOLELOADS(N64_CONSOLECPU),
   .DE25_CONSOLECVTSD(N64_CONSOLECPU),
   .DE25_CONSOLEMULD(N64_CONSOLECPU),
   .DE25_CONSOLEADD(N64_CONSOLEADD),
   .DE25_CONSOLERDP(N64_CONSOLERDP),
   .DE25_CONSOLESI(N64_CONSOLESI),
   // Quartus Pro maps a value to a std_logic generic by enumeration position ('U' 0, 'X' 1, '0' 2, '1' 3)
   .DE25_ERRBITS(3),
   .use2Xclock(3)
`else
   .use2Xclock(1'b1)
`endif
)
n64top
(
`ifdef MISTER_DE25
   .pll_unlocked(pll_unlocked),
   .dbg_ext(n64_dbg_ext),
   .CONSOLERDP(~status[108]),
`endif
   .clk1x(clk_1x),          
   .clk93(clk_93),          
   //.clk93(clk_1x),          
   .clk2x(clk_2x),          
   //.clk2x(clk_1x),          
   .clkvid(clk_vid),
   .reset(reset_or),
   .softreset(joy[14]),
   .pause(OSD_STATUS),
   .errorCodesOn(status[2]),
   .fpscountOn(status[28]),
   
   .REGION(region),
   .FIXEDBLANKS(~fixed_blanks_off && ~clean_hdmi),
   
   .CROPVERTICAL(status[45:44]),
   .VI_BILINEAROFF(status[32]),
   .VI_DEBLUR(status[89]),
   .VI_GAMMAOFF(status[33]),
   .VI_DEDITHEROFF(status[87]),
   .VI_DEDITHERFORCE(status[88]),
   .VI_AAOFF(status[35]),
   .VI_DIVOTOFF(status[36]),
   .VI_NOISEOFF(status[37]),
   .VI_7BITPERCOLOR(~status[104]),
   .VI_DIRECTFBMODE(clean_hdmi),
   
   .CICTYPE(status[68:65]),
   .RAMSIZE8(~status[70]),
   .FASTRAM(status[83]),
   .FASTROM(status[106]),
   .INSTRCACHEON(~status[93]),
   .DATACACHEON(~status[43]),
   .DATACACHESLOW(status[27:24]),
   .DATACACHEFORCEWEB(status[29]),
   .DATACACHETLBON(~status[100]),
   //.RANDOMMISS(status[97:94]),
   .RANDOMMISS(4'd0),
   .DISABLE_BOOTCOUNT(status[98]),
   .DISABLE_DTLBMINI(status[99]), 
   .DDR3SLOW(status[23:20]),
   .DISABLEFILTER(status[30]),
   .DISABLEDITHER(status[31]),
   .DISABLELOD(status[34]),
   
   .write9(!status[11]), 
   .read9(!status[12]),  
   .wait9(!status[13]), 
   .writeZ(!status[14]),
   .readZ(!status[15]),
   
   // savestates              
   .increaseSSHeaderCount (!status[46]),
   .save_state            (0), //(ss_save),
   .load_state            (ss_load),
   .savestate_number      (ss_slot),
   .state_loaded          (),
   
   // PIFROM download port
   .pifrom_wraddress  (pifrom_wraddress),
   .pifrom_wrdata     (pifrom_wrdata   ),
   .pifrom_wren       (pifrom_wren     ),
                      
   // RDRAM           
`ifdef MISTER_DE25
   .ddr3_BUSY         (dds_busy        ),
   .ddr3_BURSTCNT     (dds_burstcnt    ),
   .ddr3_ADDR         (dds_addr        ),
   .ddr3_DOUT         (dds_dout        ),
   .ddr3_DOUT_READY   (dds_dout_ready  ),
   .ddr3_RD           (dds_rd          ),
   .ddr3_DIN          (dds_din         ),
   .ddr3_BE           (dds_be          ),
   .ddr3_WE           (dds_we          ),
`else
   .ddr3_BUSY         (DDRAM_BUSY      ),
   .ddr3_BURSTCNT     (DDRAM_BURSTCNT  ),
   .ddr3_ADDR         (DDRAM_ADDR      ),
   .ddr3_DOUT         (DDRAM_DOUT      ),
   .ddr3_DOUT_READY   (DDRAM_DOUT_READY),
   .ddr3_RD           (DDRAM_RD        ),
   .ddr3_DIN          (DDRAM_DIN       ),
   .ddr3_BE           (DDRAM_BE        ),
   .ddr3_WE           (DDRAM_WE        ),
`endif
                      
   // ROM+SRAM+FLASH  
   .cartAvailable     (cart_loaded       ),
   .romcopy_start     (romcopy_start     ),
   .romcopy_size      (romcopy_size      ),
   .ddDiskAvailable   (ddDisk_loaded     ),
   .ddIplAvailable    (ddIpl_loaded      ),
   .ddDevMode         (status[107]       ),
   .hpsRTC            (RTC               ),
   
   .sdram_ena         (sdram_ena         ),
   .sdram_rnw         (sdram_rnw         ),
   .sdram_Adr         (sdram_Adr         ),
   .sdram_be          (sdram_be          ),
   .sdram_dataWrite   (sdram_dataWrite   ),
   .sdram_reqprocessed(sdram_reqprocessed),
   .sdram_done        (sdram_done        ),
   .sdram_dataRead    (sdram_dataRead    ),
      
   // pad
   .PADTYPE0         (status[51:49]),
   .PADTYPE1         (status[54:52]),
   .PADTYPE2         (status[57:55]),
   .PADTYPE3         (status[60:58]),
   .MOUSETYPE        (status[86:84]),
   .PADDPADSWAP      (status[92]),
   .rumble           (rumble),
   .pad_A            ({joy4[ 4],joy3[ 4],joy2[ 4],joy[ 4]}),
   .pad_B            ({joy4[ 5],joy3[ 5],joy2[ 5],joy[ 5]}),
   .pad_Z            ({status[61]? joy3[11] : status[62]? joy2[11] : joy4[ 9],status[62]? joy[11] : joy3[ 9],status[61] ? joy[ 11] :joy2[ 9],joy[ 9]}),
   .pad_START        ({joy4[ 6],joy3[ 6],joy2[ 6],joy[ 6]}),
   .pad_DPAD_UP      ({joy4[ 3],joy3[ 3],joy2[ 3],joy[ 3]}),
   .pad_DPAD_DOWN    ({joy4[ 2],joy3[ 2],joy2[ 2],joy[ 2]}),
   .pad_DPAD_LEFT    ({joy4[ 1],joy3[ 1],joy2[ 1],joy[ 1]}),
   .pad_DPAD_RIGHT   ({joy4[ 0],joy3[ 0],joy2[ 0],joy[ 0]}),
   .pad_L            ({joy4[ 7],joy3[ 7],joy2[ 7],joy[ 7]}),
   .pad_R            ({joy4[ 8],joy3[ 8],joy2[ 8],joy[ 8]}),
   .pad_C_UP         ({joy4[10],joy3[10],joy2[10],joy[10]}),
   .pad_C_DOWN       ({joy4[12],joy3[12],joy2[12],joy[12]}),
   .pad_C_LEFT       ({joy4[13],joy3[13],joy2[13],joy[13]}),
   .pad_C_RIGHT      ({joy4[11],joy3[11],joy2[11],joy[11]}),
   .pad_0_analog_h   (joystick_analog_l0[7:0]),
   .pad_0_analog_v   (joystick_analog_l0[15:8]),
   .pad_1_analog_h   (joystick_analog_l1[7:0]),
   .pad_1_analog_v   (joystick_analog_l1[15:8]),
   .pad_2_analog_h   (joystick_analog_l2[7:0]),
   .pad_2_analog_v   (joystick_analog_l2[15:8]),
   .pad_3_analog_h   (joystick_analog_l3[7:0]),
   .pad_3_analog_v   (joystick_analog_l3[15:8]),
   .MouseEvent(mouse[24]),
   .MouseLeft(mouse[0]),
   .MouseRight(mouse[1]),
   .MouseMiddle(mouse[2]),
   .MouseX({mouse[4],mouse[15:8]}),
   .MouseY({mouse[5],mouse[23:16]}),
   .KeyboardPS2Key(ps2_key),
   .KeyBoardLED(ps2_kbd_led_status),
 
    // snac  
   .PIFCOMPARE             (status[91]),
   .snac                   (snac),
   .command_startSNAC      (command_start),
   .command_padindexSNAC   (command_padindex),
   .command_sendCntSNAC    (command_sendCnt),
   .command_receiveCntSNAC (command_receiveCnt),
   .toPad_enaSNAC          (toPad_ena),
   .toPad_dataSNAC         (toPad_data),
   .toPad_readySNAC        (toPad_ready),
   .toPIF_enaSNAC          (toPIF_ena),
   .toPIF_timeoutSNAC      (toPIF_timeout),
   .toPIF_dataSNAC         (toPIF_data),
	
   // audio
   .DISABLE_AI       (status[101]),
   .DISABLE_AI_IRQ   (status[102]),
   .sound_out_left   (AUDIO_L),
   .sound_out_right  (AUDIO_R),  
   
   // Saves
   .SAVETYPE         (status[77:75]),
   .CONTROLLERPAK    (status[71]),
   .TRANSFERPAK      (status[73]),
   
   .save             (bk_save),
   .load             (bk_load),
   .mounted          (use_img),
   .changePending    (bk_pending),
   .save_ongoing     (),
   .save_rd          (sd_rd),
   .save_wr          (sd_wr),
   .save_lba         (sd_lba),
   .save_ack         (sd_ack), 
   .save_write       (sd_buff_wr),
   .save_addr        (sd_buff_addr),
   .save_dataIn      (sd_buff_dout),
   .save_dataOut     (sd_buff_din),
   
   // video out   
   .video_hsync      (VGA_HS),
   .video_vsync      (VGA_VS),
   .video_hblank     (HBlank),
   .video_vblank     (VBlank),
   .video_ce         (video_ce),
   .video_interlace  (Interlaced),
   .video_r          (VGA_R),
   .video_g          (VGA_G),
   .video_b          (VGA_B),
   
   .video_FB_en      (video_FB_en),
   .video_FB_base    (video_FB_base),
   .video_FB_sizeX   (video_FB_sizeX),
   .video_FB_sizeY   (video_FB_sizeY)
);

assign CLK_VIDEO = clk_vid;
assign VGA_DE = ~(HBlank | VBlank);
assign VGA_F1 = clean_hdmi ? 1'b0 : Interlaced ^ status[1];
assign VGA_SL = 0;
assign VGA_DISABLE = 0;

assign CE_PIXEL = video_ce;
   
reg [11:0] ARCoreX = 12'd4;
reg [11:0] ARCoreY = 12'd3;
   
always @(posedge clk_1x) begin
   if (fixed_blanks_off || clean_hdmi) begin // fixed blanks off
      ARCoreX <= 12'd4;
      ARCoreY <= 12'd3;
   end else begin
      if (status[79]) begin // PAL
         case(status[45:44]) // crop
            2'b00 : begin ARCoreX <= 12'd512 ; ARCoreY <= 12'd387 ; end
            2'b01 : begin ARCoreX <= 12'd1024; ARCoreY <= 12'd731 ; end
            2'b10 : begin ARCoreX <= 12'd2048; ARCoreY <= 12'd1419; end
         endcase;
      end else begin // NTSC
         case(status[45:44]) // crop
            2'b00 : begin ARCoreX <= 12'd512 ; ARCoreY <= 12'd381 ; end
            2'b01 : begin ARCoreX <= 12'd1280; ARCoreY <= 12'd889 ; end
            2'b10 : begin ARCoreX <= 12'd2560; ARCoreY <= 12'd1714; end
         endcase;
      end
   end
end
   
wire [1:0] ar = status[48:47];
assign VIDEO_ARX = (!ar) ? ARCoreX : (ar - 1'd1);
assign VIDEO_ARY = (!ar) ? ARCoreY : 12'd0;

////////////////////////////  SNAC  ///////////////////////////////////

`ifdef MISTER_DE25
assign USER_OUT = '1;
`else
wire snac;
wire dataIn;
wire dataOut;
wire command_start;
wire [1:0]command_padindex;
wire [5:0]command_sendCnt;
wire [5:0]command_receiveCnt;
wire toPad_ena;
wire [7:0]toPad_data;
wire toPad_ready;
wire toPIF_timeout;
wire toPIF_ena;
wire [7:0]toPIF_data;

//d-  io[1] pad1
//d+  io[0] pad2
//rx- io[5] pad3
//rx+ io[4] pad4

always @(posedge clk_1x) begin
	if (snac) begin
		case (command_padindex)
			2'd0: begin//port1
				USER_OUT[1] <= dataOut;
				dataIn <= USER_IN[1];
			end
			2'd1: begin//port2
				USER_OUT[0] <= dataOut;
				dataIn <= USER_IN[0];
			end
			2'd2: begin//port3
				USER_OUT[5] <= dataOut;
				dataIn <= USER_IN[5];
			end
			2'd3: begin//port4
				USER_OUT[4] <= dataOut;
				dataIn <= USER_IN[4];
			end
		endcase
		USER_OUT[2] <= 1'b1;
		USER_OUT[3] <= 1'b1;
		USER_OUT[6] <= 1'b1;
	end else begin
		USER_OUT <= '1;
	end
end

N64_SNAC N64_SNAC_inst
(
	.reset(reset_or),
	.clk_1x(clk_1x) ,	// input clk1x 62.5mhz
	.output1(dataOut) ,
	.input1(dataIn),
	.start(command_start),
	.dataOut(toPIF_data),
	.cmdData(toPad_data),
	.byteRec(toPIF_ena),
	.ready(toPad_ready),
	.toPad_ena(toPad_ena),
	.timeout(toPIF_timeout),
	.receiveCnt(command_receiveCnt),
	.sendCnt(command_sendCnt)
);
`endif

endmodule
