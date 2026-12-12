//============================================================================
//  marineb_board - Orca Marine Boy board family for the Vastar core
//  Copyright (C) 2026 Rodimus
//  Based on MAME marineb.cpp (Zsolt Vasvari, BSD-3-Clause)
//
//  One Z80 at 3 MHz, AY-3-8910 (or two AY-3-8912: Wanted, Battle Cruiser M-12), 32x32 tilemap (2bpp 8x8, colour RAM,
//  column scroll, 2 palette bank bits), up to 14 sprites (16x16 / 32x32, 2bpp) from video / colour RAM (Hoccer: its
//  own sprite RAM), 256-colour palette from two PROMs. Everything runs on clk (49.152 MHz): pixel 6 MHz (125 / 1024),
//  CPU = pixel / 2, AY = pixel / 4. Raster 384 x 260 (60.1 Hz), visible x 0-255, y 16-239.
//  Each line is rendered during the line before into the line buffer (pr 6): tiles (all 256 pixels), then sprites in
//  the driver's order; scan-out reads it through the colour PROMs.
//  flags2[2:0] = screen variant: 0 marineb, 1 changes, 2 springer, 3 hoccer, 4 hopprobo, 5 wanted, 6 bcruzm12.
//  Pools: z80_0, ay_0 / ay_1, main ROM (maincpu), tile ROMs (bgtile blocks, both addressed: 0x10000 lo / 0x12000 hi),
//  sprite ROMs (sprite blocks, planes at 0 / +0x2000 on one address), PROM R / G blocks, RAM pr 0 videoram, pr 1 colour
//  RAM, pr 3 work RAM (B = hiscore), pr 4 Hoccer sprite RAM, pr 6 line buffer.
//============================================================================

module marineb_board
(
    input  logic        clk,
    input  logic        reset,              // active low
    input  logic        pause,
    input  logic  [7:0] flags2,
    input  logic [39:0] in_ports,           // P1, P2, SYSTEM, DSW
    input  logic        crt_flip,
    input  logic  [3:0] h_center, v_center,

    output logic  [7:0] video_r, video_g, video_b,
    output logic        video_hsync, video_vsync,   // active high (as the Vastar board)
    output logic        video_hblank, video_vblank,
    output logic        ce_pix,
    output logic signed [15:0] sound,

    input  logic [15:0] hs_address,
    input  logic  [7:0] hs_data_in,
    output logic  [7:0] hs_data_out,
    input  logic        hs_write,
    input  logic        hs_access,          // hiscore access in progress (video RAM entries take the renderer port)

    output chip_pool_pkg::z80r_i_t   z80_i,
    input  chip_pool_pkg::z80r_o_t   z80_o,
    output chip_pool_pkg::ay8910_i_t ay_0_i,
    input  chip_pool_pkg::ay8910_o_t ay_0_o,
    output chip_pool_pkg::ay8910_i_t ay_1_i,
    input  chip_pool_pkg::ay8910_o_t ay_1_o,

    output logic [14:0] main_rom_a,
    input  logic  [7:0] main_rom_d,
    output logic [12:0] tile_rom_a,
    input  logic  [7:0] tile_lo_d, tile_hi_d,
    output logic [12:0] spr_rom_a,
    input  logic  [7:0] spr0_d, spr1_d,
    output logic  [7:0] prom_a,
    input  logic  [7:0] prom_1_d, prom_2_d,

    output ram_pool_pkg::pram_i_t [9:0] pr_i,
    input  ram_pool_pkg::pram_o_t [9:0] pr_o
);

wire [2:0] v = flags2[2:0];
wire v_changes  = v == 3'd1;
wire v_hoccer   = v == 3'd3;
wire v_hopprobo = v == 3'd4;
wire v_spring   = (v == 3'd2) | (v == 3'd5) | (v == 3'd6);  // screen_update_springer (Springer, Wanted, M-12)
wire v_wanted   = (v == 3'd5) | (v == 3'd6);                // two AY-3-8912, IRQ instead of NMI
wire inv_flip   = (v == 3'd2) | (v == 3'd6);                // flip latch outputs inverted
wire chars1024  = v_hopprobo | v_wanted;
wire planes_swp = v_wanted;                                  // Wanted char layout: planes {4, 0}
wire spr_packed = v_changes | v_hoccer;                      // Changes sprite layouts (planes packed in one byte)
wire [4:0] scroll_cols = (v == 3'd0) ? 5'd24 : v_changes ? 5'd26 : 5'd0;

wire [7:0] p1 = in_ports[7:0], p2 = in_ports[15:8], sys_in = in_ports[23:16], dsw = in_ports[31:24];

/////////////////////////////  clock enables  /////////////////////////////

reg  [9:0] pacc = 10'd0;
wire [10:0] pacc_n = {1'b0, pacc} + 11'd125;
always_ff @(posedge clk) pacc <= pacc_n[9:0];
wire cep = pacc_n[10];                                       // 6 MHz pixel
reg  [1:0] pdiv = 2'd0;
always_ff @(posedge clk) if (cep) pdiv <= pdiv + 2'd1;
wire ce_cpu = cep & ~pdiv[0];                                // 3 MHz
wire ce_ay  = cep & (pdiv == 2'd0) & ~pause;                 // 1.5 MHz
assign ce_pix = cep;

/////////////////////////////  video timing  /////////////////////////////

reg [8:0] hcnt = 9'd0, vcnt = 9'd0;
wire h_last = hcnt == 9'd383;
wire [8:0] vnext = (vcnt == 9'd259) ? 9'd0 : vcnt + 9'd1;
always_ff @(posedge clk) if (cep) begin
    hcnt <= h_last ? 9'd0 : hcnt + 9'd1;
    if (h_last) vcnt <= vnext;
end
wire line_start = cep & h_last;                              // the next line begins: render the one after it

wire [8:0] hs0 = 9'd296 + {{5{h_center[3]}}, h_center};
wire [8:0] vs0 = 9'd244 + {{5{v_center[3]}}, v_center};
reg hb_r = 1'b1, vb_r = 1'b1, hs_r = 1'b0, vs_r = 1'b0;
wire [8:0] hn = h_last ? 9'd0 : hcnt + 9'd1;
wire [8:0] vn = h_last ? vnext : vcnt;
always_ff @(posedge clk) if (cep) begin                       // registered with the pixel (scan-out below)
    hb_r <= hn >= 9'd256;
    vb_r <= (vn < 9'd16) | (vn >= 9'd240);
    hs_r <= (hn >= hs0) & (hn < hs0 + 9'd32);
    vs_r <= (vn >= vs0) & (vn < vs0 + 9'd3);
end
assign video_hblank = hb_r, video_vblank = vb_r, video_hsync = hs_r, video_vsync = vs_r;

/////////////////////////////  CPU  /////////////////////////////

wire [15:0] ma = z80_o.a;
wire m_mreq = ~z80_o.mreq_n & z80_o.rfsh_n, m_wr = ~z80_o.wr_n;
wire m_iow  = ~z80_o.iorq_n & z80_o.m1_n & ~z80_o.wr_n;
wire m_rom  = m_mreq & ~ma[15];
wire m_work = m_mreq & (ma[15:11] == 5'b10000);              // 8000-87FF
wire m_vram = m_mreq & (ma[15:10] == 6'b100010);             // 8800-8BFF
wire m_spr  = m_mreq & (ma[15:6]  == 10'b1000110000);        // 8C00-8C3F (Hoccer)
wire m_cram = m_mreq & (ma[15:10] == 6'b100100);             // 9000-93FF
wire m_io   = m_mreq & (ma[15:13] == 3'b101);                // A000-BFFF

reg  [7:0] colscroll = 8'd0;
reg  [1:0] pbank = 2'd0;
reg  [2:0] latch = 3'd0;                                     // LS259: q0 interrupt enable, q1 flip y, q2 flip x
always_ff @(posedge clk) begin
    if (!reset) begin colscroll <= 8'd0; pbank <= 2'd0; latch <= 3'd0; end
    else if (m_mreq & m_wr) begin
        if (ma == 16'h9800) colscroll <= z80_o.dout;
        if (ma == 16'h9A00) pbank[0] <= z80_o.dout[0];
        if (ma == 16'h9C00) pbank[1] <= z80_o.dout[0];
        if (ma[15:3] == 13'h1400 && ma[2:0] < 3'd3) latch[ma[1:0]] <= z80_o.dout[0];   // A000-A002
    end
end
wire flip_y = latch[1] ^ inv_flip;                          // the game's own flip (partial in hardware: sprite x
wire flip_x = latch[2] ^ inv_flip;                          // is not mirrored, the game does it); OSD Flip = CRT Flip below

wire [7:0] io_d = (ma[12:11] == 2'd0) ? p2 : (ma[12:11] == 2'd1) ? p1 : (ma[12:11] == 2'd2) ? dsw : sys_in;
assign main_rom_a = ma[14:0];
assign z80_i.di = m_rom ? main_rom_d : m_work ? pr_o[3].a_q : m_vram ? pr_o[0].a_q : m_spr ? pr_o[4].a_q :
                  m_cram ? pr_o[1].a_q : m_io ? io_d : 8'h00;

// vblank interrupt (line 240): NMI (Wanted / M-12: IRQ) while enabled; clearing the enable drops the line
reg int_line = 1'b0;
always_ff @(posedge clk) begin
    if (!reset || !latch[0]) int_line <= 1'b0;
    else if (cep && hcnt == 9'd0 && vcnt == 9'd240) int_line <= 1'b1;
end
assign z80_i.reset_n = reset; assign z80_i.ce = ce_cpu & ~pause; assign z80_i.wait_n = 1'b1;
assign z80_i.nmi_n = ~(int_line & ~v_wanted); assign z80_i.int_n = ~(int_line & v_wanted);

/////////////////////////////  sound  /////////////////////////////
// I/O writes: Marine Boy family 08 / 09 = AY address / data; Wanted / M-12 00 / 01 AY 1, 02 / 03 AY 2

wire ay0_sel = v_wanted ? (z80_o.a[7:1] == 7'h00) : (z80_o.a[7:1] == 7'h04);
wire ay1_sel = v_wanted & (z80_o.a[7:1] == 7'h01);
assign ay_0_i.rst = ~reset; assign ay_0_i.ce = ce_ay; assign ay_0_i.sel = 1'b1; assign ay_0_i.bc2 = 1'b1;
assign ay_0_i.bdir = m_iow & ay0_sel; assign ay_0_i.bc1 = m_iow & ay0_sel & ~z80_o.a[0];
assign ay_0_i.din = z80_o.dout; assign ay_0_i.ioa_in = 8'h00; assign ay_0_i.iob_in = 8'h00; assign ay_0_i.ym = 1'b0;
assign ay_1_i.rst = ~reset | ~v_wanted; assign ay_1_i.ce = ce_ay; assign ay_1_i.sel = 1'b1; assign ay_1_i.bc2 = 1'b1;
assign ay_1_i.bdir = m_iow & ay1_sel; assign ay_1_i.bc1 = m_iow & ay1_sel & ~z80_o.a[0];
assign ay_1_i.din = z80_o.dout; assign ay_1_i.ioa_in = 8'h00; assign ay_1_i.iob_in = 8'h00; assign ay_1_i.ym = 1'b0;

// DC blockers: the AY's legacy output curve idles at mix = -12288 (reset value = that level, no start-up step)
reg  signed [32:0] dc0 = -33'sd402653184, dc1 = -33'sd402653184;
wire signed [17:0] x0 = $signed(ay_0_o.mix) - dc0[32:15];
wire signed [17:0] x1 = $signed(ay_1_o.mix) - dc1[32:15];
always_ff @(posedge clk) begin
    if (!reset) begin dc0 <= -33'sd402653184; dc1 <= -33'sd402653184; end
    else if (ce_ay) begin dc0 <= dc0 + {{15{x0[17]}}, x0}; dc1 <= dc1 + {{15{x1[17]}}, x1}; end
end
wire signed [18:0] xs = {x0[17], x0} + {x1[17], x1};
assign sound = v_wanted ? xs[17:2] : x0[16:1];               // routes 0.25 + 0.25 / 0.5

/////////////////////////////  RAM pool  /////////////////////////////

// pr 3: work RAM (A = CPU, B = hiscore)
assign pr_i[3].a_addr = {5'd0, ma[10:0]}; assign pr_i[3].a_d = z80_o.dout; assign pr_i[3].a_we = m_work & m_wr;
// hiscore: work RAM 8000-87FF on pr 3 port B; video RAM 8800-8BFF on pr 0 port B (the renderer's port, owned by
// the hiscore block while it accesses video RAM; CPU paused)
wire hs_vram = hs_address[15:10] == 6'b100010;
reg  hs_vram_r = 1'b0;
always_ff @(posedge clk) hs_vram_r <= hs_vram;
assign pr_i[3].b_addr = {5'd0, hs_address[10:0]}; assign pr_i[3].b_d = hs_data_in; assign pr_i[3].b_we = hs_write & ~hs_vram;
assign hs_data_out = hs_vram_r ? pr_o[0].b_q : pr_o[3].b_q;
wire hs_vtake = hs_access & hs_vram;

// pr 0 videoram, pr 1 colour RAM, pr 4 Hoccer sprite RAM: A = CPU, B = renderer; a B read of the address A writes in
// that clock takes the written byte (cross-port collisions are undefined on Cyclone V)
wire [9:0] vr_b, cr_b;
wire [5:0] sp_b;
assign pr_i[0].a_addr = {6'd0, ma[9:0]}; assign pr_i[0].a_d = z80_o.dout; assign pr_i[0].a_we = m_vram & m_wr;
assign pr_i[0].b_addr = {6'd0, hs_vtake ? hs_address[9:0] : vr_b}; assign pr_i[0].b_d = hs_data_in; assign pr_i[0].b_we = hs_vtake & hs_write;
assign pr_i[1].a_addr = {6'd0, ma[9:0]}; assign pr_i[1].a_d = z80_o.dout; assign pr_i[1].a_we = m_cram & m_wr;
assign pr_i[1].b_addr = {6'd0, cr_b}; assign pr_i[1].b_d = 8'd0; assign pr_i[1].b_we = 1'b0;
assign pr_i[4].a_addr = {10'd0, ma[5:0]}; assign pr_i[4].a_d = z80_o.dout; assign pr_i[4].a_we = m_spr & m_wr;
assign pr_i[4].b_addr = {10'd0, sp_b}; assign pr_i[4].b_d = 8'd0; assign pr_i[4].b_we = 1'b0;
reg vr_col = 1'b0, cr_col = 1'b0, sp_col = 1'b0;
reg [7:0] cpu_wd;
always_ff @(posedge clk) begin
    vr_col <= m_vram & m_wr & (ma[9:0] == vr_b);
    cr_col <= m_cram & m_wr & (ma[9:0] == cr_b);
    sp_col <= m_spr & m_wr & (ma[5:0] == sp_b);
    cpu_wd <= z80_o.dout;
end
wire [7:0] vr_q = vr_col ? cpu_wd : pr_o[0].b_q;
wire [7:0] cr_q = cr_col ? cpu_wd : pr_o[1].b_q;
wire [7:0] sp_q = sp_col ? cpu_wd : pr_o[4].b_q;

// pr 6: line buffer, 2 pages x 256 palette indexes; A = renderer (next line's page), B = scan-out (this line's page)
wire [8:0] lb_a_addr, lb_b_addr;
wire [7:0] lb_a_d;
wire       lb_a_we;
assign pr_i[6].a_addr = {7'd0, lb_a_addr}; assign pr_i[6].a_d = lb_a_d; assign pr_i[6].a_we = lb_a_we;
assign pr_i[6].b_addr = {7'd0, lb_b_addr}; assign pr_i[6].b_d = 8'd0; assign pr_i[6].b_we = 1'b0;

assign pr_i[2] = '0; assign pr_i[5] = '0; assign pr_i[7] = '0; assign pr_i[8] = '0; assign pr_i[9] = '0;

/////////////////////////////  scan-out  /////////////////////////////
// Between pixel strobes the next pixel is read: line buffer -> colour PROMs -> resistor weights; registered on the
// strobe that shows it. Palette: R = PROM1 bits 0-2, G = PROM1 bit 3 + PROM2 bits 0-1, B = PROM2 bits 2-3
// (weights 0x21 / 0x47 / 0x97; blue has no 0x21 bit).

// CRT Flip (OSD Flip Screen): 180 degrees in the board's own scan-out - each line renders the mirrored source line
// (renderer ly) and is read back x-mirrored; visible 0-255 x 16-239 maps onto itself (x -> 255 - x, y -> 255 - y)
assign lb_b_addr = {vn[0], crt_flip ? ~hn[7:0] : hn[7:0]};
assign prom_a    = pr_o[6].b_q;
function automatic [7:0] dac(input logic b0, input logic b1, input logic b2);
    dac = (b0 ? 8'h21 : 8'h00) + (b1 ? 8'h47 : 8'h00) + (b2 ? 8'h97 : 8'h00);
endfunction
always_ff @(posedge clk) if (cep) begin
    video_r <= (hn >= 9'd256 || vn < 9'd16 || vn >= 9'd240) ? 8'd0 : dac(prom_1_d[0], prom_1_d[1], prom_1_d[2]);
    video_g <= (hn >= 9'd256 || vn < 9'd16 || vn >= 9'd240) ? 8'd0 : dac(prom_1_d[3], prom_2_d[0], prom_2_d[1]);
    video_b <= (hn >= 9'd256 || vn < 9'd16 || vn >= 9'd240) ? 8'd0 : dac(1'b0, prom_2_d[2], prom_2_d[3]);
end

/////////////////////////////  renderer  /////////////////////////////
// line_start: render line ly = the line after the one starting, into page ly[0].
//   tiles: x 0..255, one a clock, 2-stage pipeline (video / colour RAM -> tile ROM -> line buffer)
//   sprites: per sprite 2 attribute reads, then one pixel a clock (sprite ROM -> line buffer); pen 0 transparent

typedef enum logic [3:0] { R_IDLE, R_TILE, R_SA, R_SB, R_SC, R_SD, R_SPX } rst_t;
rst_t rs = R_IDLE;
reg  [7:0] dl;                              // display line being rendered (line buffer page dl[0])
wire [7:0] ly = crt_flip ? ~dl : dl;        // source line
reg  [8:0] tx;                              // tile issue x (0..257)
reg  [4:0] sk;                              // sprite slot
reg  [5:0] si;                              // sprite pixel 0..size

// --- tiles
wire [7:0] tmx  = flip_x ? ~tx[7:0] : tx[7:0];
wire [7:0] tmy0 = flip_y ? ~ly : ly;
wire [7:0] tmy  = tmy0 + (({3'b000, tmx[7:3]} < {3'b000, scroll_cols}) ? colscroll : 8'd0);
reg        t1_v, t2_v;
reg  [7:0] t1_x, t2_x;
reg  [2:0] t1_px, t1_py;
reg  [1:0] t2_px;
reg  [5:0] t2_col;
reg        t2_hi;
wire [9:0] tcode = {cr_q[7:6], vr_q};
wire [2:0] t_pxf = cr_q[5] ? ~t1_px : t1_px;        // colour RAM bit 5 = tile flip x, bit 4 = flip y (TILE_FLIPXY)
wire [2:0] t_pyf = cr_q[4] ? ~t1_py : t1_py;
always_ff @(posedge clk) begin
    t1_v <= (rs == R_TILE) & ~tx[8]; t1_x <= tx[7:0]; t1_px <= tmx[2:0]; t1_py <= tmy[2:0];
    t2_v <= t1_v; t2_x <= t1_x; t2_px <= t_pxf[1:0]; t2_col <= {v_hoccer ? 2'b00 : pbank, cr_q[3:0]}; t2_hi <= chars1024 & tcode[9];
end
wire [7:0] tbyte = t2_hi ? tile_hi_d : tile_lo_d;
wire [1:0] tpen  = planes_swp ? {tbyte[3 - t2_px], tbyte[7 - t2_px]} : {tbyte[7 - t2_px], tbyte[3 - t2_px]};
assign tile_rom_a = {tcode[8:0], t_pxf[2], t_pyf};

// --- sprites: slot k -> source offset (o2), size, drawn at all
reg  [9:0] s_o2;
reg        s_big, s_ok, s_wrapbig;
always_comb begin
    s_o2 = 10'd0; s_big = 1'b0; s_ok = 1'b0; s_wrapbig = 1'b0;
    if (v_changes) begin
        if (sk < 5'd6) begin s_o2 = 10'h01A + {5'd0, 5'd5 - sk}; s_ok = 1'b1; end
        else if (sk == 5'd6) begin s_o2 = 10'h3DF; s_big = 1'b1; s_ok = 1'b1; s_wrapbig = 1'b1; end
    end else if (v_hoccer) begin
        if (sk < 5'd8) begin s_o2 = 10'h018 + {5'd0, 5'd7 - sk}; s_ok = 1'b1; end
    end else if (sk < 5'd16) begin
        s_ok = ((5'd15 - sk) != 5'd0) & ((5'd15 - sk) != 5'd2);
        s_big = (5'd15 - sk) < 5'd4;
        if (v_spring | v_hopprobo) s_o2 = 10'h010 + {5'd0, 5'd15 - sk};
        else s_o2 = ((5'd15 - sk) < 5'd8) ? 10'h018 + {5'd0, 5'd15 - sk} : 10'h3D0 + {5'd0, 5'd15 - sk};
    end
end

// attribute reads: A code / sy, B sx / col
assign vr_b = (rs == R_TILE) ? {tmy[7:3], tmx[7:3]} : (rs == R_SA) ? s_o2 : s_o2 + 10'h020;
assign cr_b = vr_b;
assign sp_b = (rs == R_SA) ? s_o2[5:0] : s_o2[5:0] + 6'h20;
reg  [7:0] a_code, a_sy;
reg  [8:0] s_x, s_y;                        // signed screen position
reg        s_fx, s_fy, s_wrap;
reg  [7:0] s_code, s_col;
reg  [5:0] s_size;
reg  [4:0] s_row;

// per-variant placement (the driver's screen_update_* formulas)
wire [7:0] a_sx  = v_hoccer ? sp_q : vr_q;
wire [7:0] a_col = cr_q;
wire [5:0] sz    = s_big ? 6'd32 : 6'd16;
wire       fx0   = v_spring ? ~a_code[1] : a_code[1];
wire       fy0   = ~a_code[0];
wire [8:0] sx0   = v_spring ? (9'd240 - {1'b0, a_sx} - (s_big ? 9'd16 : 9'd0)) : {1'b0, a_sx};
wire [8:0] sy0   = {1'b0, a_sy};
wire [8:0] sy1   = flip_y ? sy0 : 9'd256 - {3'd0, sz} - sy0;
wire       fy1   = flip_y ? fy0 : ~fy0;
wire [8:0] sx1   = v_hoccer ? (flip_x ? 9'd240 - sx0 : sx0) :
                   (v_spring | v_hopprobo) ? (flip_x ? sx0 : sx0 - 9'd1) : (flip_x ? sx0 + 9'd1 : sx0);
wire       fx1   = (v_hoccer & flip_x) ? ~fx0 : fx0;
wire [7:0] code1 = v_changes ? (s_big ? {4'd0, a_code[7:4]} : {2'd0, a_code[7:2]}) :
                   v_hoccer ? {2'd0, a_code[7:2]} :
                   s_big ? {2'd0, a_code[3:2], a_code[7:4]} : {2'd0, a_code[7:2]};
wire [7:0] col1  = v_hoccer ? {4'd0, a_col[3:0]} : (v_changes & s_big) ? a_col : {2'd0, pbank, a_col[3:0]};   // colour % gfx colours
wire [9:0] dy    = {2'b00, ly} - {s_y[8], s_y};
wire       hit   = ~dy[9] & (dy < {4'd0, s_size});

// sprite pixel: column c, row r -> ROM byte, pen
wire [4:0] scol  = s_fx ? (s_size[5] ? 5'd31 - si[4:0] : 5'd15 - si[4:0]) : si[4:0];
wire [4:0] r     = s_row;
wire [2:0] sc_l  = scol[2:0];
wire [12:0] sa_mb = s_size[5] ? {s_code[5:0], r[4], scol[4], r[3], scol[3], r[2:0]}      // code*128 + 64 r4 + 32 c4 + 16 r3 + 8 c3
                              : {s_code[7:0], r[3], scol[3], r[2:0]};                       // code*32 + 16 r3 + 8 c3
wire [12:0] sa_ch = s_size[5] ? {1'b1, s_code[3:0], r[4], scol[4], r[3], scol[3:2], r[2:0]} // 0x1000 + code*256 + ...
                              : {1'b0, s_code[5:0], r[3], scol[3:2], r[2:0]};              // code*64 + 32 r3 + 8 c[3:2]
assign spr_rom_a = spr_packed ? sa_ch : sa_mb;
reg        p_v;
reg  [8:0] p_x;
reg  [2:0] p_c;
always_ff @(posedge clk) begin
    p_v <= (rs == R_SPX) & (si < s_size);
    p_x <= s_x + {3'd0, si};
    p_c <= sc_l;
end
wire [1:0] spen = spr_packed ? {spr0_d[7 - p_c[1:0]], spr0_d[3 - p_c[1:0]]} : {spr0_d[7 - p_c], spr1_d[7 - p_c]};
wire       p_in = s_wrap | ~p_x[8];

// line buffer writes: tile stage 2, or a sprite pixel
assign lb_a_addr = t2_v ? {dl[0], t2_x} : {dl[0], p_x[7:0]};
assign lb_a_d    = t2_v ? {t2_col, tpen} : {s_col[5:0], spen} ;
assign lb_a_we   = t2_v | (p_v & p_in & (spen != 2'd0));

always_ff @(posedge clk) begin
    if (!reset) rs <= R_IDLE;
    else if (line_start) begin rs <= R_TILE; tx <= 9'd0; dl <= (vnext == 9'd259) ? 8'd0 : vnext[7:0] + 8'd1; end
    else case (rs)
        R_TILE: begin tx <= tx + 9'd1; if (tx == 9'd257) begin rs <= R_SA; sk <= 5'd0; end end
        R_SA:   if (!s_ok) begin if (sk == 5'd15) rs <= R_IDLE; else sk <= sk + 5'd1; end
                else rs <= R_SB;                                  // code / sy addressed
        R_SB:   begin a_code <= v_hoccer ? sp_q : vr_q; a_sy <= cr_q; rs <= R_SC; end   // sx / col addressed
        R_SC:   begin
                    s_x <= sx1; s_y <= sy1; s_fx <= fx1; s_fy <= fy1; s_code <= code1; s_col <= col1;
                    s_size <= sz; s_wrap <= s_wrapbig; rs <= R_SD;
                end
        R_SD:   if (hit) begin s_row <= s_fy ? (s_size[5] ? 5'd31 - dy[4:0] : 5'd15 - dy[4:0]) : dy[4:0]; si <= 6'd0;
                               rs <= R_SPX; end
                else if (sk == 5'd15) rs <= R_IDLE; else begin sk <= sk + 5'd1; rs <= R_SA; end
        R_SPX:  begin
                    si <= si + 6'd1;
                    if (si == s_size) begin if (sk == 5'd15) rs <= R_IDLE; else begin sk <= sk + 5'd1; rs <= R_SA; end end
                end
        default: rs <= R_IDLE;
    endcase
end

endmodule
