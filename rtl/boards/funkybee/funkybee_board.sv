//============================================================================
//  funkybee_board - Orca Funky Bee / Sky Lancer board for the Vastar core
//  Copyright (C) 2026 Rodimus
//  Based on MAME funkybee.cpp (Zsolt Vasvari, BSD-3-Clause)
//
//  One Z80 at 3.072 MHz, AY-3-8912 (port A = DSW), 32x32 tilemap (2bpp 8x8, video RAM A000 / colour RAM C000, one row
//  of 32 bytes per 0x100 block) with horizontal scroll, 16 sprites (8x32, 2bpp) and two 8-pixel character columns (32
//  rows each, own x) from the RAM's unused blocks, two gfx banks (8K each), 32-colour PROM. All on clk (49.152 MHz):
//  pixel 6.144 MHz (clk / 8), CPU = pixel / 2, AY = pixel / 4. Raster 384 x 264, visible x 12-247, y 0-223.
//  Each line is rendered during the line before into the line buffer (pr 6): tiles (all 256 pixels), sprites, columns
//  (the driver's order); scan-out reads it through the colour PROM.
//  Pools: z80_0, ay_0, main ROM (maincpu), gfx bank 1 / 2 = bgtile blocks (0x10000 / 0x12000, one address), PROM R
//  block; RAM pr 0 video RAM (8K), pr 1 colour RAM (8K), pr 3 work RAM (B = hiscore), pr 6 line buffer.
//============================================================================

module funkybee_board
(
    input  logic        clk,
    input  logic        reset,              // active low
    input  logic        pause,
    input  logic [39:0] in_ports,           // IN0, IN1, -, DSW, IN2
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

    output chip_pool_pkg::z80r_i_t   z80_i,
    input  chip_pool_pkg::z80r_o_t   z80_o,
    output chip_pool_pkg::ay8910_i_t ay_0_i,
    input  chip_pool_pkg::ay8910_o_t ay_0_o,

    output logic [14:0] main_rom_a,
    input  logic  [7:0] main_rom_d,
    output logic [12:0] gfx_rom_a,
    input  logic  [7:0] gfx1_d, gfx2_d,
    output logic  [7:0] prom_a,
    input  logic  [7:0] prom_d,

    output ram_pool_pkg::pram_i_t [9:0] pr_i,
    input  ram_pool_pkg::pram_o_t [9:0] pr_o
);

wire [7:0] in0 = in_ports[7:0], in1 = in_ports[15:8], dsw = in_ports[31:24], in2 = in_ports[39:32];

/////////////////////////////  clock enables  /////////////////////////////

reg [2:0] cdiv = 3'd0;
always_ff @(posedge clk) cdiv <= cdiv + 3'd1;
wire cep = cdiv == 3'd7;                                     // 6.144 MHz pixel
reg [1:0] pdiv = 2'd0;
always_ff @(posedge clk) if (cep) pdiv <= pdiv + 2'd1;
wire ce_cpu = cep & ~pdiv[0];                                // 3.072 MHz
wire ce_ay  = cep & (pdiv == 2'd0) & ~pause;                 // 1.536 MHz
assign ce_pix = cep;

/////////////////////////////  video timing  /////////////////////////////

reg [8:0] hcnt = 9'd0, vcnt = 9'd0;
wire h_last = hcnt == 9'd383;
wire [8:0] vnext = (vcnt == 9'd263) ? 9'd0 : vcnt + 9'd1;
always_ff @(posedge clk) if (cep) begin
    hcnt <= h_last ? 9'd0 : hcnt + 9'd1;
    if (h_last) vcnt <= vnext;
end
wire line_start = cep & h_last;

wire [8:0] hs0 = 9'd288 + {{5{h_center[3]}}, h_center};
wire [8:0] vs0 = 9'd240 + {{5{v_center[3]}}, v_center};
wire [8:0] hn = h_last ? 9'd0 : hcnt + 9'd1;
wire [8:0] vn = h_last ? vnext : vcnt;
wire blank_n = (hn < 9'd12) | (hn >= 9'd248) | (vn >= 9'd224);
reg hb_r = 1'b1, vb_r = 1'b1, hs_r = 1'b0, vs_r = 1'b0;
always_ff @(posedge clk) if (cep) begin
    hb_r <= (hn < 9'd12) | (hn >= 9'd248);
    vb_r <= vn >= 9'd224;
    hs_r <= (hn >= hs0) & (hn < hs0 + 9'd32);
    vs_r <= (vn >= vs0) & (vn < vs0 + 9'd3);
end
assign video_hblank = hb_r, video_vblank = vb_r, video_hsync = hs_r, video_vsync = vs_r;

/////////////////////////////  CPU  /////////////////////////////

wire [15:0] ma = z80_o.a;
wire m_mreq = ~z80_o.mreq_n & z80_o.rfsh_n, m_wr = ~z80_o.wr_n;
wire m_iow  = ~z80_o.iorq_n & z80_o.m1_n & ~z80_o.wr_n;
wire m_ior  = ~z80_o.iorq_n & z80_o.m1_n & ~z80_o.rd_n;
wire m_ack  = ~z80_o.iorq_n & ~z80_o.m1_n;                  // interrupt acknowledge
wire m_rom  = m_mreq & (ma < 16'h5000);
wire m_work = m_mreq & (ma[15:11] == 5'b10000);              // 8000-87FF
wire m_vram = m_mreq & (ma[15:13] == 3'b101);                // A000-BFFF
wire m_cram = m_mreq & (ma[15:13] == 3'b110);                // C000-DFFF
wire m_in   = m_mreq & (ma[15:11] == 5'b11111);              // F800-F802

reg  [7:0] scroll = 8'd0;
reg        flip_l = 1'b0, gfx_bank = 1'b0;                   // LS259 E800: q0 flip screen, q5 gfx bank
always_ff @(posedge clk) begin
    if (!reset) begin scroll <= 8'd0; flip_l <= 1'b0; gfx_bank <= 1'b0; end
    else if (m_mreq & m_wr) begin
        if (ma == 16'hE000) scroll <= z80_o.dout;
        if (ma == 16'hE800) flip_l <= z80_o.dout[0];
        if (ma == 16'hE805) gfx_bank <= z80_o.dout[0];
    end
end
wire flip = flip_l;                                          // the game's own flip (partial in hardware: sprite x and
                                                             // the columns' x registers are the game's job); OSD Flip = CRT Flip below

wire [7:0] in_d = (ma[1:0] == 2'd0) ? in0 : (ma[1:0] == 2'd1) ? in1 : (ma[1:0] == 2'd2) ? in2 : 8'h00;
assign main_rom_a = ma[14:0];
assign z80_i.di = m_ack ? 8'hFF : m_ior ? ((z80_o.a[7:0] == 8'h02) ? ay_0_o.dout : 8'hFF) :
                  m_rom ? main_rom_d : m_work ? pr_o[3].a_q : m_vram ? pr_o[0].a_q : m_cram ? pr_o[1].a_q :
                  m_in ? in_d : 8'h00;

// vblank IRQ (line 224), held until the CPU acknowledges it
reg irq = 1'b0;
always_ff @(posedge clk) begin
    if (!reset || m_ack) irq <= 1'b0;
    else if (cep && hcnt == 9'd0 && vcnt == 9'd224) irq <= 1'b1;
end
assign z80_i.reset_n = reset; assign z80_i.ce = ce_cpu & ~pause; assign z80_i.wait_n = 1'b1;
assign z80_i.int_n = ~irq; assign z80_i.nmi_n = 1'b1;

/////////////////////////////  sound  /////////////////////////////
// I/O 00 address, 01 data, 02 read (port A = DSW)

wire ay_sel = z80_o.a[7:2] == 6'd0;
assign ay_0_i.rst = ~reset; assign ay_0_i.ce = ce_ay; assign ay_0_i.sel = 1'b1; assign ay_0_i.bc2 = 1'b1;
assign ay_0_i.bdir = m_iow & ay_sel & ~z80_o.a[1];
assign ay_0_i.bc1  = (m_iow & ay_sel & (z80_o.a[1:0] == 2'd0)) | (m_ior & ay_sel & (z80_o.a[1:0] == 2'd2));
assign ay_0_i.din = z80_o.dout; assign ay_0_i.ioa_in = dsw; assign ay_0_i.iob_in = 8'hFF; assign ay_0_i.ym = 1'b0;

// DC blocker: the AY's legacy output curve idles at mix = -12288 (reset value = that level); route 0.5
reg  signed [32:0] dc0 = -33'sd402653184;
wire signed [17:0] x0 = $signed(ay_0_o.mix) - dc0[32:15];
always_ff @(posedge clk) begin
    if (!reset) dc0 <= -33'sd402653184;
    else if (ce_ay) dc0 <= dc0 + {{15{x0[17]}}, x0};
end
assign sound = x0[16:1];

/////////////////////////////  RAM pool  /////////////////////////////

assign pr_i[3].a_addr = {5'd0, ma[10:0]}; assign pr_i[3].a_d = z80_o.dout; assign pr_i[3].a_we = m_work & m_wr;
assign pr_i[3].b_addr = {5'd0, hs_address[10:0]}; assign pr_i[3].b_d = hs_data_in; assign pr_i[3].b_we = hs_write;
assign hs_data_out = pr_o[3].b_q;

// pr 0 video RAM, pr 1 colour RAM (8K): A = CPU, B = renderer; a B read of the address A writes in that clock takes the
// written byte (cross-port collisions are undefined on Cyclone V)
logic [12:0] vr_b, cr_b;
assign pr_i[0].a_addr = {3'd0, ma[12:0]}; assign pr_i[0].a_d = z80_o.dout; assign pr_i[0].a_we = m_vram & m_wr;
assign pr_i[0].b_addr = {3'd0, vr_b}; assign pr_i[0].b_d = 8'd0; assign pr_i[0].b_we = 1'b0;
assign pr_i[1].a_addr = {3'd0, ma[12:0]}; assign pr_i[1].a_d = z80_o.dout; assign pr_i[1].a_we = m_cram & m_wr;
assign pr_i[1].b_addr = {3'd0, cr_b}; assign pr_i[1].b_d = 8'd0; assign pr_i[1].b_we = 1'b0;
reg vr_col = 1'b0, cr_col = 1'b0;
reg [7:0] cpu_wd;
always_ff @(posedge clk) begin
    vr_col <= m_vram & m_wr & (ma[12:0] == vr_b);
    cr_col <= m_cram & m_wr & (ma[12:0] == cr_b);
    cpu_wd <= z80_o.dout;
end
wire [7:0] vr_q = vr_col ? cpu_wd : pr_o[0].b_q;
wire [7:0] cr_q = cr_col ? cpu_wd : pr_o[1].b_q;

// pr 6: line buffer, 2 pages x 256 palette indexes; A = renderer, B = scan-out
wire [8:0] lb_a_addr;
wire [7:0] lb_a_d;
wire       lb_a_we;
assign pr_i[6].a_addr = {7'd0, lb_a_addr}; assign pr_i[6].a_d = lb_a_d; assign pr_i[6].a_we = lb_a_we;
// CRT Flip (OSD Flip Screen): 180 degrees in the board's own scan-out - each line renders the mirrored source line
// (renderer ly) and is read back x-mirrored; visible 12-247 x 0-223 maps onto itself (x -> 259 - x, y -> 223 - y)
assign pr_i[6].b_addr = {7'd0, vn[0], crt_flip ? 8'd3 - hn[7:0] : hn[7:0]}; assign pr_i[6].b_d = 8'd0; assign pr_i[6].b_we = 1'b0;

assign pr_i[2] = '0; assign pr_i[4] = '0; assign pr_i[5] = '0; assign pr_i[7] = '0; assign pr_i[8] = '0; assign pr_i[9] = '0;

/////////////////////////////  scan-out  /////////////////////////////
// PROM: R = bits 0-2, G = bits 3-5, B = bits 6-7 (weights 0x21 / 0x47 / 0x97; blue has no 0x21 bit)

assign prom_a = {3'd0, pr_o[6].b_q[4:0]};
function automatic [7:0] dac(input logic b0, input logic b1, input logic b2);
    dac = (b0 ? 8'h21 : 8'h00) + (b1 ? 8'h47 : 8'h00) + (b2 ? 8'h97 : 8'h00);
endfunction
always_ff @(posedge clk) if (cep) begin
    video_r <= blank_n ? 8'd0 : dac(prom_d[0], prom_d[1], prom_d[2]);
    video_g <= blank_n ? 8'd0 : dac(prom_d[3], prom_d[4], prom_d[5]);
    video_b <= blank_n ? 8'd0 : dac(1'b0, prom_d[6], prom_d[7]);
end

/////////////////////////////  renderer  /////////////////////////////
// line_start: render line ly (the one after the line starting) into page ly[0].
//   tiles: x 0..255, one a clock (RAM -> gfx ROM -> line buffer); opaque
//   sprites: offs 15..0: 2 attribute reads, hit test, 8 pixels (pen 0 transparent)
//   columns: 2 x (code + colour read, x read, 8 pixels)

typedef enum logic [3:0] { R_IDLE, R_TILE, R_SA, R_SB, R_SC, R_SD, R_SPX, R_CA, R_CB, R_CC, R_CPX } rst_t;
rst_t rs = R_IDLE;
reg  [7:0] dl;                              // display line being rendered (line buffer page dl[0])
wire [7:0] ly = crt_flip ? 8'd223 - dl : dl;   // source line
reg  [8:0] tx;
reg  [3:0] sk;                              // sprite slot (offs = 15 - sk)
reg        ck;                              // column 0 / 1
reg  [3:0] si;                              // pixel 0..8

wire [7:0] lyf = flip ? ~ly : ly;

// --- tiles: screen x -> map x = x + scroll (flipped: ~(x + scroll)); map y = y (flipped ~y)
wire [7:0] ux  = tx[7:0] + scroll;
wire [7:0] tmx = flip ? ~ux : ux;
reg        t1_v, t2_v;
reg  [7:0] t1_x, t2_x;
reg  [2:0] t1_px;
reg  [1:0] t2_px, t2_col;
wire [8:0] tcode = {cr_q[7], vr_q};
always_ff @(posedge clk) begin
    t1_v <= (rs == R_TILE) & ~tx[8]; t1_x <= tx[7:0]; t1_px <= tmx[2:0];
    t2_v <= t1_v; t2_x <= t1_x; t2_px <= t1_px[1:0]; t2_col <= cr_q[1:0];
end

// --- sprites
wire [3:0] so = 4'd15 - sk;
reg  [7:0] a_attr;
reg  [9:0] s_y;                             // signed
reg  [7:0] s_x;
reg  [6:0] s_code;
reg  [1:0] s_col;
reg        s_fy;
reg  [4:0] s_row;
wire [9:0] sy0 = 10'd224 - {2'd0, cr_q} + (flip ? 10'd32 : 10'd0);
wire [9:0] dy  = {2'd0, ly} - s_y;
wire       hit = ~dy[9] & (dy < 10'd32);

// --- columns
reg  [7:0] c_code, c_x;
reg  [1:0] c_col;

// RAM B addresses per state
always_comb begin
    vr_b = 13'd0; cr_b = 13'd0;
    case (rs)
        R_TILE:  begin vr_b = {lyf[7:3], 3'd0, tmx[7:3]}; cr_b = vr_b; end
        R_SA:    begin vr_b = {9'h1E0, so}; cr_b = vr_b; end                     // attr / sy
        R_SB:    begin vr_b = {9'h1E1, so}; cr_b = vr_b; end                     // sx / colour
        R_CA:    begin vr_b = {4'b1110, ck, 3'b000, lyf[7:3]}; cr_b = {9'h1F1, 3'b000, ck}; end   // 1C00 / 1D00 + row, 1F10 / 1F11
        R_CB:    begin vr_b = {9'h1F1, (flip ? {3'b111, ~ck} : {3'b000, ck})}; cr_b = 13'd0; end   // 1F10 / 1F11 or 1F1F / 1F1E
        default: ;
    endcase
end

// gfx ROM address: tiles / columns = char layout (code * 16 + x[2] * 8 + y), sprites = code * 64 + y[4:3] * 16 + x[2] * 8 + y[2:0]
reg  [2:0] p_c;
reg        p_v;                             // pixel valid
reg  [8:0] p_x;
reg  [3:0] p_col;                           // palette group: sprites 4-7 (entries 16-31), columns 0-3
wire [2:0] sc  = flip ? 3'd7 - si[2:0] : si[2:0];       // sprite / column glyph x (both flip x with the screen)
wire [2:0] cy  = flip ? ~ly[2:0] : ly[2:0];             // column glyph row
always_comb begin
    if (rs == R_TILE)      gfx_rom_a = {tcode, t1_px[2], lyf[2:0]};        // address of the pixel in stage 1
    else if (rs == R_SPX)  gfx_rom_a = {s_code, s_row[4:3], sc[2], s_row[2:0]};
    else                   gfx_rom_a = {1'b0, c_code, sc[2], cy};
end
always_ff @(posedge clk) begin
    p_v   <= ((rs == R_SPX) | (rs == R_CPX)) & (si < 4'd8);
    p_x   <= (rs == R_SPX) ? {1'b0, s_x} + {5'd0, si} : {1'b0, c_x} + {5'd0, si};
    p_c   <= sc;
    p_col <= (rs == R_SPX) ? {2'b01, s_col} : {2'b00, c_col};
end
wire [7:0] gbyte = gfx_bank ? gfx2_d : gfx1_d;
wire [1:0] tpen  = {gbyte[7 - t2_px], gbyte[3 - t2_px]};
wire [1:0] spen  = {gbyte[7 - p_c[1:0]], gbyte[3 - p_c[1:0]]};

assign lb_a_addr = t2_v ? {dl[0], t2_x} : {dl[0], p_x[7:0]};
assign lb_a_d    = t2_v ? {4'd0, t2_col, tpen} : {2'd0, p_col, spen};
assign lb_a_we   = t2_v | (p_v & ~p_x[8] & (spen != 2'd0));

always_ff @(posedge clk) begin
    if (!reset) rs <= R_IDLE;
    else if (line_start) begin rs <= R_TILE; tx <= 9'd0; dl <= (vnext == 9'd263) ? 8'd0 : vnext[7:0] + 8'd1; end
    else case (rs)
        R_TILE: begin tx <= tx + 9'd1; if (tx == 9'd257) begin rs <= R_SA; sk <= 4'd0; end end
        R_SA:   rs <= R_SB;
        R_SB:   begin a_attr <= vr_q; s_y <= sy0; rs <= R_SC; end
        R_SC:   begin
                    s_x <= vr_q; s_col <= cr_q[1:0];
                    s_code <= {a_attr[1], a_attr[7:2]}; s_fy <= a_attr[0]; rs <= R_SD;
                end
        R_SD:   if (hit) begin s_row <= s_fy ? 5'd31 - dy[4:0] : dy[4:0]; si <= 4'd0; rs <= R_SPX; end
                else if (sk == 4'd15) begin rs <= R_CA; ck <= 1'b0; end
                else begin sk <= sk + 4'd1; rs <= R_SA; end
        R_SPX:  begin
                    si <= si + 4'd1;
                    if (si == 4'd8) begin
                        if (sk == 4'd15) begin rs <= R_CA; ck <= 1'b0; end
                        else begin sk <= sk + 4'd1; rs <= R_SA; end
                    end
                end
        R_CA:   rs <= R_CB;
        R_CB:   begin c_code <= vr_q; c_col <= cr_q[1:0]; rs <= R_CC; end
        R_CC:   begin c_x <= vr_q; si <= 4'd0; rs <= R_CPX; end
        R_CPX:  begin
                    si <= si + 4'd1;
                    if (si == 4'd8) begin if (ck) rs <= R_IDLE; else begin ck <= 1'b1; rs <= R_CA; end end
                end
        default: rs <= R_IDLE;
    endcase
end

endmodule
