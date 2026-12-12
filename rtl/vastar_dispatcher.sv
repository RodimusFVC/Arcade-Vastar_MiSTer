//============================================================================
//
//  Vastar dispatcher: ROM load map, shared CPU / sound chip / ROM / RAM pools, and the boards
//  (rtl/boards/vastar/Vastar_CPU.sv, carrying the Zodiack CPU / audio logic and the Orca OVG-40c video board;
//  rtl/boards/marineb/marineb_board.sv, the Orca Marine Boy family, selected by mb;
//  rtl/boards/funkybee/funkybee_board.sv, Orca Funky Bee / Sky Lancer, selected by fb;
//  rtl/boards/espial/espial_video.sv, Orca Espial / Net Wars video on the Zodiack CPU board, inside main_pcb (esp))
//  Copyright (C) 2026 Rodimus
//
//  Permission is hereby granted, free of charge, to any person obtaining a
//  copy of this software and associated documentation files (the "Software"),
//  to deal in the Software without restriction, including without limitation
//  the rights to use, copy, modify, merge, publish, distribute, sublicense,
//  and/or sell copies of the Software, and to permit persons to whom the
//  Software is furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in
//  all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
//  FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
//  DEALINGS IN THE SOFTWARE.
//
//============================================================================

module vastar_dispatcher
(
	input                reset,
	input                clk_49m,

	input         [39:0] in_ports,          // board input ports (top ctl_port_map): P1 / IN0, P2 / IN1, SYSTEM / DSW0, DSW1, DSW2

    input                rot_flip,
	input                ovg,
	input                zod,
	input                percuss,
	input                horz,
	input                crt_flip,
	input                mb,                // Marine Boy board (game-ID byte 0 bit 5)
	input                fb,                // Funky Bee board (game-ID byte 0 bit 6)
	input                esp,               // Espial video board on the Zodiack CPU board (game-ID byte 0 bit 7)
	input          [7:0] flags2,            // game-ID byte 3: Marine Boy screen variant / Espial board [0] Net Wars
	output         [7:0] mb_r, mb_g, mb_b,  // Marine Boy / Funky Bee / Espial board RGB (8 bit; the Vastar board's is video_r / g / b)

	output               video_hsync, video_vsync, video_csync,
	output               video_hblank, video_vblank,
	output               ce_pix,
	output         [4:0] video_r, video_g, video_b,

	output signed [15:0] sound,

	input          [3:0] h_center, v_center,

	input         [24:0] ioctl_addr,
	input          [7:0] ioctl_data,
	input                ioctl_wr,
	input          [7:0] ioctl_index,

	input                pause,

	input         [15:0] hs_address,
	input          [7:0] hs_data_in,
	output         [7:0] hs_data_out,
	input                hs_write,
	input                hs_access          // hiscore read / write in progress
);

wire main_rom_cs_i, sub_rom_cs_i, fgtile_cs_i;
wire sprite0_cs_i, sprite1_cs_i;
wire bgtile0_cs_i, bgtile1_cs_i;
wire prom_r_cs_i, prom_g_cs_i, prom_b_cs_i, prom_unk_cs_i;
wire ovg_prom_cs_i;

wire ioctl_wr_cpu = ioctl_wr && (ioctl_index == 8'd0);

selector DLSEL
(
	.ioctl_addr(ioctl_addr),
	.main_rom_cs(main_rom_cs_i),
	.sub_rom_cs(sub_rom_cs_i),
	.fgtile_cs(fgtile_cs_i),
	.sprite0_cs(sprite0_cs_i),
	.sprite1_cs(sprite1_cs_i),
	.bgtile0_cs(bgtile0_cs_i),
	.bgtile1_cs(bgtile1_cs_i),
	.prom_r_cs(prom_r_cs_i),
	.prom_g_cs(prom_g_cs_i),
	.prom_b_cs(prom_b_cs_i),
	.prom_unk_cs(prom_unk_cs_i),
	.ovg_prom_cs(ovg_prom_cs_i)
);

/////////////////////////////  Shared CPU / sound chip pool  /////////////////////////////

// z80_0: main CPU (Vastar CPU board, Zodiack CPU board); z80_1: sub CPU (Vastar) / audio CPU (Zodiack). Both must stay
chip_pool_pkg::z80r_i_t [1:0] z80_i;
chip_pool_pkg::z80r_o_t [1:0] z80_o;

wire [15:0] z80_0_a, z80_1_a;
wire  [7:0] z80_0_do, z80_1_do;
wire        z80_0_m1_n, z80_0_mreq_n, z80_0_iorq_n, z80_0_rd_n, z80_0_wr_n, z80_0_rfsh_n;
wire        z80_1_m1_n, z80_1_mreq_n, z80_1_iorq_n, z80_1_rd_n, z80_1_wr_n, z80_1_rfsh_n;

t80sv_T80s z80_0
(
	.RESET_n(z80_i[0].reset_n), .CLK(clk_49m), .CEN(z80_i[0].ce), .WAIT_n(1'b1), .BUSRQ_n(1'b1), .OUT0(1'b0),
	.INT_n(z80_i[0].int_n), .NMI_n(z80_i[0].nmi_n),
	.M1_n(z80_0_m1_n), .MREQ_n(z80_0_mreq_n), .IORQ_n(z80_0_iorq_n),
	.RD_n(z80_0_rd_n), .WR_n(z80_0_wr_n), .RFSH_n(z80_0_rfsh_n),
	.A(z80_0_a), .DI(z80_i[0].di), .DO(z80_0_do)
);
assign z80_o[0].a = z80_0_a;         assign z80_o[0].dout = z80_0_do;
assign z80_o[0].m1_n = z80_0_m1_n;   assign z80_o[0].mreq_n = z80_0_mreq_n; assign z80_o[0].iorq_n = z80_0_iorq_n;
assign z80_o[0].rd_n = z80_0_rd_n;   assign z80_o[0].wr_n = z80_0_wr_n;     assign z80_o[0].rfsh_n = z80_0_rfsh_n;

t80sv_T80s z80_1
(
	.RESET_n(z80_i[1].reset_n), .CLK(clk_49m), .CEN(z80_i[1].ce), .WAIT_n(1'b1), .BUSRQ_n(1'b1), .OUT0(1'b0),
	.INT_n(z80_i[1].int_n), .NMI_n(z80_i[1].nmi_n),
	.M1_n(z80_1_m1_n), .MREQ_n(z80_1_mreq_n), .IORQ_n(z80_1_iorq_n),
	.RD_n(z80_1_rd_n), .WR_n(z80_1_wr_n), .RFSH_n(z80_1_rfsh_n),
	.A(z80_1_a), .DI(z80_i[1].di), .DO(z80_1_do)
);
assign z80_o[1].a = z80_1_a;         assign z80_o[1].dout = z80_1_do;
assign z80_o[1].m1_n = z80_1_m1_n;   assign z80_o[1].mreq_n = z80_1_mreq_n; assign z80_o[1].iorq_n = z80_1_iorq_n;
assign z80_o[1].rd_n = z80_1_rd_n;   assign z80_o[1].wr_n = z80_1_wr_n;     assign z80_o[1].rfsh_n = z80_1_rfsh_n;

chip_pool_pkg::ay8910_i_t ay_0_i;
chip_pool_pkg::ay8910_o_t ay_0_o;

// ay_0: AY-3-8910 at 18.432 MHz / 12 (ay8910sv; default tables = legacy output, 1K loads; both ports have read callbacks = DIP switches)
ay8910sv_fleet #(.PORTA_PINS(1'b1), .PORTB_PINS(1'b1)) ay_0 (.clk(clk_49m), .i(ay_0_i), .o(ay_0_o));

// ay_1: Marine Boy board's second AY-3-8912 (Wanted, Battle Cruiser M-12), 1.5 MHz; no port reads
chip_pool_pkg::ay8910_i_t ay_1_i;
chip_pool_pkg::ay8910_o_t ay_1_o;
ay8910sv_fleet ay_1 (.clk(clk_49m), .i(ay_1_i), .o(ay_1_o));

/////////////////////////////  Shared ROM blocks  /////////////////////////////

wire [14:0] main_rom_a;
wire [12:0] sub_rom_a, fgtile_rom_a, bgtile0_rom_a, bgtile1_rom_a, sprite_rom_a;
wire  [7:0] prom_a, prom_unk_a;
wire [13:0] ovg_gfx_a;
wire  [5:0] ovg_prom_a;
wire  [7:0] main_rom_d, sub_rom_d, fgtile_rom_d, bgtile0_rom_d, bgtile1_rom_d, sprite0_rom_d, sprite1_rom_d;
wire  [7:0] prom_r_d, prom_g_d, prom_b_d, prom_unk_d, ovg_gfx_d, ovg_prom_d;

eprom_32k main_rom (.CLK(clk_49m), .ADDR(main_rom_a), .CLK_DL(clk_49m),
	.ADDR_DL(ioctl_addr), .DATA_IN(ioctl_data), .CS_DL(main_rom_cs_i), .WR(ioctl_wr_cpu), .DATA(main_rom_d));
eprom_8k sub_rom (.CLK(clk_49m), .ADDR(sub_rom_a), .CLK_DL(clk_49m),
	.ADDR_DL(ioctl_addr), .DATA_IN(ioctl_data), .CS_DL(sub_rom_cs_i), .WR(ioctl_wr_cpu), .DATA(sub_rom_d));
// OVG-40c video board gfx (0x3000) lives in the fgtile block (0000-1FFF) and sprite0's first 4K (2000-2FFF): the
// OVG sets have no Vastar tiles / sprites, so in OVG mode those two read ports take the OVG address
wire [12:0] fgtile_addr = ovg ? ovg_gfx_a[12:0]        : fgtile_rom_a;
wire [12:0] sprite0_addr = ovg ? {1'b0, ovg_gfx_a[11:0]} : sprite_rom_a;
reg   [1:0] ovg_gfx_sel;
always @(posedge clk_49m) ovg_gfx_sel <= ovg_gfx_a[13:12];
assign ovg_gfx_d = ovg_gfx_sel[1] ? (ovg_gfx_sel[0] ? 8'h00 : sprite0_rom_d) : fgtile_rom_d;
eprom_8k fgtile_rom (.CLK(clk_49m), .ADDR(fgtile_addr), .CLK_DL(clk_49m),
	.ADDR_DL(ioctl_addr), .DATA_IN(ioctl_data), .CS_DL(fgtile_cs_i), .WR(ioctl_wr_cpu), .DATA(fgtile_rom_d));
eprom_8k bgtile_rom0 (.CLK(clk_49m), .ADDR(bgtile0_rom_a), .CLK_DL(clk_49m),
	.ADDR_DL(ioctl_addr), .DATA_IN(ioctl_data), .CS_DL(bgtile1_cs_i), .WR(ioctl_wr_cpu), .DATA(bgtile0_rom_d));
eprom_8k bgtile_rom1 (.CLK(clk_49m), .ADDR(bgtile1_rom_a), .CLK_DL(clk_49m),
	.ADDR_DL(ioctl_addr), .DATA_IN(ioctl_data), .CS_DL(bgtile0_cs_i), .WR(ioctl_wr_cpu), .DATA(bgtile1_rom_d));
eprom_8k sprite_rom0 (.CLK(clk_49m), .ADDR(sprite0_addr), .CLK_DL(clk_49m),
	.ADDR_DL(ioctl_addr), .DATA_IN(ioctl_data), .CS_DL(sprite0_cs_i), .WR(ioctl_wr_cpu), .DATA(sprite0_rom_d));
eprom_8k sprite_rom1 (.CLK(clk_49m), .ADDR(sprite_rom_a), .CLK_DL(clk_49m),
	.ADDR_DL(ioctl_addr), .DATA_IN(ioctl_data), .CS_DL(sprite1_cs_i), .WR(ioctl_wr_cpu), .DATA(sprite1_rom_d));
eprom_256b prom_r_rom (.CLK(clk_49m), .ADDR(prom_a), .CLK_DL(clk_49m),
	.ADDR_DL(ioctl_addr), .DATA_IN(ioctl_data), .CS_DL(prom_r_cs_i), .WR(ioctl_wr_cpu), .DATA(prom_r_d));
eprom_256b prom_g_rom (.CLK(clk_49m), .ADDR(prom_a), .CLK_DL(clk_49m),
	.ADDR_DL(ioctl_addr), .DATA_IN(ioctl_data), .CS_DL(prom_g_cs_i), .WR(ioctl_wr_cpu), .DATA(prom_g_d));
eprom_256b prom_b_rom (.CLK(clk_49m), .ADDR(prom_a), .CLK_DL(clk_49m),
	.ADDR_DL(ioctl_addr), .DATA_IN(ioctl_data), .CS_DL(prom_b_cs_i), .WR(ioctl_wr_cpu), .DATA(prom_b_d));
eprom_256b prom_unk_rom (.CLK(clk_49m), .ADDR(prom_unk_a), .CLK_DL(clk_49m),
	.ADDR_DL(ioctl_addr), .DATA_IN(ioctl_data), .CS_DL(prom_unk_cs_i), .WR(ioctl_wr_cpu), .DATA(prom_unk_d));

reg [7:0] ovg_prom[64];
always @(posedge clk_49m) if (ioctl_wr_cpu & ovg_prom_cs_i) ovg_prom[ioctl_addr[5:0]] <= ioctl_data;
assign ovg_prom_d = ovg_prom[ovg_prom_a];

/////////////////////////////  Board RAM pool  /////////////////////////////
//   pr 0  8K   Vastar bg1 video RAM 8000 / A000 (4K)     | OVG-40c obj RAM 9000 (1K)
//   pr 1  8K   Vastar bg0 video RAM 9000 / B000 (4K)     | OVG-40c fg RAM A000 (1K)
//   pr 2  4K   Vastar fg video RAM C400-CFFF             | OVG-40c bg RAM B000 (1K)
//   pr 3  2K   CPU-shared RAM F000 / 4000 (+ hiscore)    | Zodiack main RAM 5800
//   pr 4  256  hiscore copy of the score bank
//   pr 5  1K   Zodiack audio RAM 2000
//   pr 6  512  OVG-40c line buffer (two pages)               | Vastar sprite line buffer (two pages)
//   pr 7  512  Vastar FG line buffer (two pages)
//   pr 8  512  Vastar BG0 line buffer (two pages)
//   pr 9  512  Vastar BG1 line buffer (two pages)
// Marine Boy board: pr 0 video RAM 8800 (1K), pr 1 colour RAM 9000 (1K), pr 3 work RAM 8000 (+ hiscore),
//                   pr 4 Hoccer sprite RAM 8C00 (64), pr 6 line buffer (two pages)
// Funky Bee board:  pr 0 video RAM A000 (8K), pr 1 colour RAM C000 (8K), pr 3 work RAM 8000 (+ hiscore), pr 6 line buffer
// Espial board:     pr 0 / 1 / 2 = 8000 / 8800 / 9000 (2K each: video / attribute / colour + sprite and scroll RAM),
//                   pr 3 / 5 Zodiack main / audio RAM, pr 6 line buffer
ram_pool_pkg::pram_i_t [9:0] pr_i;
ram_pool_pkg::pram_o_t [9:0] pr_o;

dpram_dc #(.widthad_a(13)) pr_0 (
	.clock_a(clk_49m), .address_a(pr_i[0].a_addr[12:0]), .data_a(pr_i[0].a_d), .wren_a(pr_i[0].a_we), .q_a(pr_o[0].a_q),
	.clock_b(clk_49m), .address_b(pr_i[0].b_addr[12:0]), .data_b(pr_i[0].b_d), .wren_b(pr_i[0].b_we), .q_b(pr_o[0].b_q));
dpram_dc #(.widthad_a(13)) pr_1 (
	.clock_a(clk_49m), .address_a(pr_i[1].a_addr[12:0]), .data_a(pr_i[1].a_d), .wren_a(pr_i[1].a_we), .q_a(pr_o[1].a_q),
	.clock_b(clk_49m), .address_b(pr_i[1].b_addr[12:0]), .data_b(pr_i[1].b_d), .wren_b(pr_i[1].b_we), .q_b(pr_o[1].b_q));
dpram_dc #(.widthad_a(12)) pr_2 (
	.clock_a(clk_49m), .address_a(pr_i[2].a_addr[11:0]), .data_a(pr_i[2].a_d), .wren_a(pr_i[2].a_we), .q_a(pr_o[2].a_q),
	.clock_b(clk_49m), .address_b(pr_i[2].b_addr[11:0]), .data_b(pr_i[2].b_d), .wren_b(pr_i[2].b_we), .q_b(pr_o[2].b_q));
dpram_dc #(.widthad_a(11)) pr_3 (
	.clock_a(clk_49m), .address_a(pr_i[3].a_addr[10:0]), .data_a(pr_i[3].a_d), .wren_a(pr_i[3].a_we), .q_a(pr_o[3].a_q),
	.clock_b(clk_49m), .address_b(pr_i[3].b_addr[10:0]), .data_b(pr_i[3].b_d), .wren_b(pr_i[3].b_we), .q_b(pr_o[3].b_q));
dpram_dc #(.widthad_a(8)) pr_4 (
	.clock_a(clk_49m), .address_a(pr_i[4].a_addr[7:0]), .data_a(pr_i[4].a_d), .wren_a(pr_i[4].a_we), .q_a(pr_o[4].a_q),
	.clock_b(clk_49m), .address_b(pr_i[4].b_addr[7:0]), .data_b(pr_i[4].b_d), .wren_b(pr_i[4].b_we), .q_b(pr_o[4].b_q));
dpram_dc #(.widthad_a(10)) pr_5 (
	.clock_a(clk_49m), .address_a(pr_i[5].a_addr[9:0]), .data_a(pr_i[5].a_d), .wren_a(pr_i[5].a_we), .q_a(pr_o[5].a_q),
	.clock_b(clk_49m), .address_b(pr_i[5].b_addr[9:0]), .data_b(pr_i[5].b_d), .wren_b(pr_i[5].b_we), .q_b(pr_o[5].b_q));
dpram_dc #(.widthad_a(9)) pr_6 (
	.clock_a(clk_49m), .address_a(pr_i[6].a_addr[8:0]), .data_a(pr_i[6].a_d), .wren_a(pr_i[6].a_we), .q_a(pr_o[6].a_q),
	.clock_b(clk_49m), .address_b(pr_i[6].b_addr[8:0]), .data_b(pr_i[6].b_d), .wren_b(pr_i[6].b_we), .q_b(pr_o[6].b_q));
dpram_dc #(.widthad_a(9)) pr_7 (
	.clock_a(clk_49m), .address_a(pr_i[7].a_addr[8:0]), .data_a(pr_i[7].a_d), .wren_a(pr_i[7].a_we), .q_a(pr_o[7].a_q),
	.clock_b(clk_49m), .address_b(pr_i[7].b_addr[8:0]), .data_b(pr_i[7].b_d), .wren_b(pr_i[7].b_we), .q_b(pr_o[7].b_q));
dpram_dc #(.widthad_a(9)) pr_8 (
	.clock_a(clk_49m), .address_a(pr_i[8].a_addr[8:0]), .data_a(pr_i[8].a_d), .wren_a(pr_i[8].a_we), .q_a(pr_o[8].a_q),
	.clock_b(clk_49m), .address_b(pr_i[8].b_addr[8:0]), .data_b(pr_i[8].b_d), .wren_b(pr_i[8].b_we), .q_b(pr_o[8].b_q));
dpram_dc #(.widthad_a(9)) pr_9 (
	.clock_a(clk_49m), .address_a(pr_i[9].a_addr[8:0]), .data_a(pr_i[9].a_d), .wren_a(pr_i[9].a_we), .q_a(pr_o[9].a_q),
	.clock_b(clk_49m), .address_b(pr_i[9].b_addr[8:0]), .data_b(pr_i[9].b_d), .wren_b(pr_i[9].b_we), .q_b(pr_o[9].b_q));

/////////////////////////////  Boards  /////////////////////////////
// Only the selected board leaves reset; it owns z80_0, ay_0, the ROM read ports and the RAM pool.

chip_pool_pkg::z80r_i_t [1:0] vs_z80_i;
chip_pool_pkg::z80r_i_t       mb_z80_i, fb_z80_i;
chip_pool_pkg::ay8910_i_t     vs_ay_0_i, mb_ay_0_i, fb_ay_0_i;
ram_pool_pkg::pram_i_t  [9:0] vs_pr_i, mb_pr_i, fb_pr_i;
wire [14:0] vs_main_rom_a, mb_main_rom_a, fb_main_rom_a;
wire [12:0] vs_bgtile0_rom_a, vs_bgtile1_rom_a, vs_sprite_rom_a, mb_tile_rom_a, mb_spr_rom_a, fb_gfx_rom_a;
wire  [7:0] vs_prom_a, mb_prom_a, fb_prom_a;
wire        vs_hsync, vs_vsync, vs_hblank, vs_vblank, vs_ce_pix, mb_hsync, mb_vsync, mb_hblank, mb_vblank, mb_ce_pix;
wire        fb_hsync, fb_vsync, fb_hblank, fb_vblank, fb_ce_pix;
wire signed [15:0] vs_sound, mb_sound, fb_sound;
wire  [7:0] vs_hs_data_out, mb_hs_data_out, fb_hs_data_out;
wire  [7:0] mbo_r, mbo_g, mbo_b, fb_r, fb_g, fb_b, es_r, es_g, es_b;

assign z80_i[0] = mb ? mb_z80_i : fb ? fb_z80_i : vs_z80_i[0];
assign z80_i[1] = vs_z80_i[1];
assign ay_0_i   = mb ? mb_ay_0_i : fb ? fb_ay_0_i : vs_ay_0_i;
assign pr_i     = mb ? mb_pr_i : fb ? fb_pr_i : vs_pr_i;
assign main_rom_a    = mb ? mb_main_rom_a : fb ? fb_main_rom_a : vs_main_rom_a;
// Marine Boy tiles / Funky Bee gfx banks: 0x10000 = bgtile_rom1 (low 8K / bank 1), 0x12000 = bgtile_rom0 (high 8K / bank 2);
// Marine Boy sprites: planes in the two sprite blocks
assign bgtile0_rom_a = mb ? mb_tile_rom_a : fb ? fb_gfx_rom_a : vs_bgtile0_rom_a;
assign bgtile1_rom_a = mb ? mb_tile_rom_a : fb ? fb_gfx_rom_a : vs_bgtile1_rom_a;
assign sprite_rom_a  = mb ? mb_spr_rom_a  : vs_sprite_rom_a;
assign prom_a        = mb ? mb_prom_a     : fb ? fb_prom_a : vs_prom_a;
assign video_hsync  = mb ? mb_hsync  : fb ? fb_hsync  : vs_hsync;
assign video_vsync  = mb ? mb_vsync  : fb ? fb_vsync  : vs_vsync;
assign video_hblank = mb ? mb_hblank : fb ? fb_hblank : vs_hblank;
assign video_vblank = mb ? mb_vblank : fb ? fb_vblank : vs_vblank;
assign ce_pix       = mb ? mb_ce_pix : fb ? fb_ce_pix : vs_ce_pix;
assign sound        = mb ? mb_sound  : fb ? fb_sound  : vs_sound;
assign hs_data_out  = mb ? mb_hs_data_out : fb ? fb_hs_data_out : vs_hs_data_out;
assign mb_r = fb ? fb_r : esp ? es_r : mbo_r; assign mb_g = fb ? fb_g : esp ? es_g : mbo_g; assign mb_b = fb ? fb_b : esp ? es_b : mbo_b;

funkybee_board fb_pcb
(
	.clk(clk_49m), .reset(reset & fb), .pause(pause), .in_ports(in_ports), .crt_flip(crt_flip),
	.h_center(h_center), .v_center(v_center),
	.video_r(fb_r), .video_g(fb_g), .video_b(fb_b), .video_hsync(fb_hsync), .video_vsync(fb_vsync),
	.video_hblank(fb_hblank), .video_vblank(fb_vblank), .ce_pix(fb_ce_pix), .sound(fb_sound),
	.hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(fb_hs_data_out), .hs_write(hs_write & fb),
	.z80_i(fb_z80_i), .z80_o(z80_o[0]), .ay_0_i(fb_ay_0_i), .ay_0_o(ay_0_o),
	.main_rom_a(fb_main_rom_a), .main_rom_d(main_rom_d),
	.gfx_rom_a(fb_gfx_rom_a), .gfx1_d(bgtile1_rom_d), .gfx2_d(bgtile0_rom_d),
	.prom_a(fb_prom_a), .prom_d(prom_r_d),
	.pr_i(fb_pr_i), .pr_o(pr_o)
);

marineb_board mb_pcb
(
	.clk(clk_49m), .reset(reset & mb), .pause(pause), .flags2(flags2), .in_ports(in_ports), .crt_flip(crt_flip),
	.h_center(h_center), .v_center(v_center),
	.video_r(mbo_r), .video_g(mbo_g), .video_b(mbo_b), .video_hsync(mb_hsync), .video_vsync(mb_vsync),
	.video_hblank(mb_hblank), .video_vblank(mb_vblank), .ce_pix(mb_ce_pix), .sound(mb_sound),
	.hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(mb_hs_data_out), .hs_write(hs_write & mb), .hs_access(hs_access & mb),
	.z80_i(mb_z80_i), .z80_o(z80_o[0]), .ay_0_i(mb_ay_0_i), .ay_0_o(ay_0_o), .ay_1_i(ay_1_i), .ay_1_o(ay_1_o),
	.main_rom_a(mb_main_rom_a), .main_rom_d(main_rom_d),
	.tile_rom_a(mb_tile_rom_a), .tile_lo_d(bgtile1_rom_d), .tile_hi_d(bgtile0_rom_d),
	.spr_rom_a(mb_spr_rom_a), .spr0_d(sprite0_rom_d), .spr1_d(sprite1_rom_d),
	.prom_a(mb_prom_a), .prom_1_d(prom_r_d), .prom_2_d(prom_g_d),
	.pr_i(mb_pr_i), .pr_o(pr_o)
);

Vastar_CPU main_pcb
(
	.reset(reset & ~mb & ~fb),
	.clk_49m(clk_49m),

	.red(video_r),
	.green(video_g),
	.blue(video_b),
	.video_hsync(vs_hsync),
	.video_vsync(vs_vsync),
	.video_csync(video_csync),
	.video_hblank(vs_hblank),
	.video_vblank(vs_vblank),
	.ce_pix(vs_ce_pix),

	.in_ports(in_ports),

    .rot_flip(rot_flip),
	.ovg(ovg),
	.zod(zod),
	.esp(esp),
	.esp_nw(flags2[0]),
	.rgb8_r(es_r), .rgb8_g(es_g), .rgb8_b(es_b),
	.percuss(percuss),
	.horz(horz),
	.crt_flip(crt_flip),

	.sound(vs_sound),

	.h_center(h_center),
	.v_center(v_center),

	.pause(pause),

	.hs_address(hs_address),
	.hs_data_out(vs_hs_data_out),
	.hs_data_in(hs_data_in),
	.hs_write(hs_write & ~mb & ~fb),
	.hs_access(hs_access & ~mb & ~fb),

	.z80_i(vs_z80_i), .z80_o(z80_o), .ay_0_i(vs_ay_0_i), .ay_0_o(ay_0_o),
	.main_rom_a(vs_main_rom_a), .main_rom_d(main_rom_d), .sub_rom_a(sub_rom_a), .sub_rom_d(sub_rom_d),
	.fgtile_rom_a(fgtile_rom_a), .fgtile_rom_d(fgtile_rom_d), .bgtile0_rom_a(vs_bgtile0_rom_a), .bgtile0_rom_d(bgtile0_rom_d),
	.bgtile1_rom_a(vs_bgtile1_rom_a), .bgtile1_rom_d(bgtile1_rom_d), .sprite_rom_a(vs_sprite_rom_a),
	.sprite0_rom_d(sprite0_rom_d), .sprite1_rom_d(sprite1_rom_d), .prom_a(vs_prom_a), .prom_r_d(prom_r_d),
	.prom_g_d(prom_g_d), .prom_b_d(prom_b_d), .prom_unk_a(prom_unk_a), .prom_unk_d(prom_unk_d), .ovg_gfx_a(ovg_gfx_a), .ovg_gfx_d(ovg_gfx_d),
	.ovg_prom_a(ovg_prom_a), .ovg_prom_d(ovg_prom_d),
	.pr_i(vs_pr_i), .pr_o(pr_o)
);

endmodule
