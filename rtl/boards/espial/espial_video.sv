//============================================================================
//  espial_video - Orca Espial / Net Wars video board for the Vastar core (on the Zodiack CPU board, Vastar_CPU.sv)
//  Copyright (C) 2026 Rodimus
//  Based on MAME espial.cpp (Brad Oliver, BSD-3-Clause)
//
//  Tilemap 32 x 32 (Net Wars 32 x 64) of 2bpp 8x8 tiles: code = video RAM + attribute bits 1-0, attribute bits 2 / 3 =
//  tile flip x / y, colour RAM bits 5-0; per-column vertical scroll (9020-903F); 16 sprites (16x16, 2bpp, planes in the
//  two halves of the sprite ROM, optional double height) from three small sprite RAMs; 256-colour palette from two PROMs.
//  CPU RAM: V = 8000-87FF (sprite RAM 0 at 8000, Espial tiles at 8400 / Net Wars at 8000), A = 8800-8FFF (sprite RAM 2 at
//  8800, attributes at 8C00 / 8800), C = 9000-97FF (sprite RAM 1 at 9000, scroll 9020, colours at 9400 / 9000).
//  Raster = the Vastar_CPU counters (h 0-383, v 0-263, visible h 0-255 x v 17-240 = screen y 16-239). Each line is rendered
//  during the previous one into the line buffer (tiles, then sprites 0-15); scan-out reads it through the PROMs.
//  OSD Flip Screen = CRT Flip in this renderer: the mirrored source line is rendered and read back x-mirrored.
//============================================================================

module espial_video
(
    input  logic        clk,
    input  logic        reset,              // active low
    input  logic        netwars,            // 32 x 64 map at V / A / C 000, 1024 tiles (Espial: 32 x 32 at 400, 768 tiles)

    input  logic [15:0] cpu_A,
    input  logic  [7:0] cpu_Dout,
    input  logic        cpu_mem_valid,      // already gated by the Espial board select
    input  logic        cpu_wr,
    output logic        cs,
    output logic  [7:0] cpu_Din,

    input  logic        cen_pix,
    input  logic  [8:0] h, v,
    input  logic        game_flip,          // 7200
    input  logic        crt_flip,           // OSD Flip Screen

    output logic  [7:0] red, green, blue,

    output logic [12:0] tile_a,             // tiles: 0x0000-0x1FFF = tile_lo, 0x2000-0x3FFF = tile_hi
    input  logic  [7:0] tile_lo_d, tile_hi_d,
    output logic [12:0] spr_a,              // sprites: plane 0 at 0x0000, plane 1 at 0x1000
    input  logic  [7:0] spr_d,
    output logic  [7:0] prom_a,
    input  logic  [7:0] prom_1_d, prom_2_d,

    output ram_pool_pkg::pram_i_t v_i, a_i, c_i, lb_i,
    input  ram_pool_pkg::pram_o_t v_o, a_o, c_o, lb_o
);

/////////////////////////////  CPU side  /////////////////////////////

assign cs = cpu_mem_valid & (cpu_A >= 16'h8000) & (cpu_A < 16'h9800);
wire [1:0]  csel = cpu_A[12:11];                             // 0 V, 1 A, 2 C
wire        cwr  = cs & cpu_wr;
assign cpu_Din = (csel == 2'd0) ? v_o.a_q : (csel == 2'd1) ? a_o.a_q : c_o.a_q;

// column scroll copy (9020-903F, also kept in C RAM for read-back)
reg [7:0] scr[32];
initial for (int i = 0; i < 32; i++) scr[i] = 8'd0;
always_ff @(posedge clk) if (cwr && cpu_A[15:5] == 11'h481) scr[cpu_A[4:0]] <= cpu_Dout;

/////////////////////////////  RAM (pool)  /////////////////////////////
// A = CPU, B = renderer; a B read of the address A writes in that clock takes the written byte (cross-port
// collisions are undefined on Cyclone V)

logic [10:0] vb, ab, cb;
assign v_i.a_addr = {5'd0, cpu_A[10:0]}; assign v_i.a_d = cpu_Dout; assign v_i.a_we = cwr & (csel == 2'd0);
assign a_i.a_addr = {5'd0, cpu_A[10:0]}; assign a_i.a_d = cpu_Dout; assign a_i.a_we = cwr & (csel == 2'd1);
assign c_i.a_addr = {5'd0, cpu_A[10:0]}; assign c_i.a_d = cpu_Dout; assign c_i.a_we = cwr & (csel == 2'd2);
assign v_i.b_addr = {5'd0, vb}; assign v_i.b_d = 8'd0; assign v_i.b_we = 1'b0;
assign a_i.b_addr = {5'd0, ab}; assign a_i.b_d = 8'd0; assign a_i.b_we = 1'b0;
assign c_i.b_addr = {5'd0, cb}; assign c_i.b_d = 8'd0; assign c_i.b_we = 1'b0;
reg v_col = 1'b0, a_col = 1'b0, c_col = 1'b0;
reg [7:0] cpu_wd;
always_ff @(posedge clk) begin
    v_col <= v_i.a_we & (cpu_A[10:0] == vb);
    a_col <= a_i.a_we & (cpu_A[10:0] == ab);
    c_col <= c_i.a_we & (cpu_A[10:0] == cb);
    cpu_wd <= cpu_Dout;
end
wire [7:0] vq = v_col ? cpu_wd : v_o.b_q;
wire [7:0] aq = a_col ? cpu_wd : a_o.b_q;
wire [7:0] cq = c_col ? cpu_wd : c_o.b_q;

/////////////////////////////  timing  /////////////////////////////

wire       h_last = h == 9'd383;
wire [8:0] hn = h_last ? 9'd0 : h + 9'd1;
wire [8:0] vn = h_last ? ((v == 9'd263) ? 9'd0 : v + 9'd1) : v;
wire       line_start = cen_pix & h_last;

/////////////////////////////  scan-out  /////////////////////////////
// palette: R = PROM1 bits 0-2, G = PROM1 bit 3 + PROM2 bits 0-1, B = PROM2 bits 2-3 (0x21 / 0x47 / 0x97)

assign lb_i.b_addr = {7'd0, vn[0], crt_flip ? ~hn[7:0] : hn[7:0]}; assign lb_i.b_d = 8'd0; assign lb_i.b_we = 1'b0;
assign prom_a = lb_o.b_q;
function automatic [7:0] dac(input logic b0, input logic b1, input logic b2);
    dac = (b0 ? 8'h21 : 8'h00) + (b1 ? 8'h47 : 8'h00) + (b2 ? 8'h97 : 8'h00);
endfunction
wire blank = (hn >= 9'd256) | (vn < 9'd17) | (vn >= 9'd241);
always_ff @(posedge clk) if (cen_pix) begin
    red   <= blank ? 8'd0 : dac(prom_1_d[0], prom_1_d[1], prom_1_d[2]);
    green <= blank ? 8'd0 : dac(prom_1_d[3], prom_2_d[0], prom_2_d[1]);
    blue  <= blank ? 8'd0 : dac(1'b0, prom_2_d[2], prom_2_d[3]);
end

/////////////////////////////  renderer  /////////////////////////////
// line_start: the next line vn begins; render display line vn + 1 (screen y = vn; mirrored: 255 - vn) into page ~vn[0]

typedef enum logic [2:0] { R_IDLE, R_TILE, R_SA, R_SB, R_SC, R_SD, R_SPX } rst_t;
rst_t rs = R_IDLE;
reg  [7:0] ly;
reg        pg;
reg  [8:0] tx;
reg  [3:0] sk;
reg  [5:0] si;

// --- tiles: map x = flip ? ~x : x; map y = (flip ? ~y : y) + scroll[map column], mod 256 (Net Wars 512)
wire [7:0] lx  = game_flip ? ~tx[7:0] : tx[7:0];
wire [8:0] my  = {1'b0, game_flip ? ~ly : ly} + {1'b0, scr[lx[7:3]]};
wire [10:0] t_idx = netwars ? {my[8:3], lx[7:3]} : {1'b1, my[7:3], lx[7:3]};
reg        t1_v, t2_v;
reg  [7:0] t1_x, t2_x;
reg  [2:0] t1_px, t1_py;
reg  [1:0] t2_px;
reg  [5:0] t2_col;
reg        t2_hi;
wire [9:0] tcode0 = {aq[1:0], vq};
wire [9:0] tcode  = (!netwars && tcode0[9:8] == 2'b11) ? {2'b00, tcode0[7:0]} : tcode0;   // 768 tiles: code % 768
wire [2:0] t_pxf  = aq[2] ? ~t1_px : t1_px;                  // TILE_FLIPYX(attr >> 2): bit 2 = flip x, bit 3 = flip y
wire [2:0] t_pyf  = aq[3] ? ~t1_py : t1_py;
always_ff @(posedge clk) begin
    t1_v <= (rs == R_TILE) & ~tx[8]; t1_x <= tx[7:0]; t1_px <= lx[2:0]; t1_py <= my[2:0];
    t2_v <= t1_v; t2_x <= t1_x; t2_px <= t_pxf[1:0]; t2_col <= cq[5:0]; t2_hi <= tcode[9];
end
wire [7:0] tbyte = t2_hi ? tile_hi_d : tile_lo_d;
wire [1:0] tpen  = {tbyte[7 - t2_px], tbyte[3 - t2_px]};

// --- sprites
reg  [7:0] e_c0, e_sy, e_fl, s_x;
reg  [5:0] s_col;
reg        s_fx;
reg  [6:0] s_code;
reg  [3:0] s_row;
wire       fx = e_fl[2] ^ game_flip, fy = e_fl[3] ^ game_flip;
wire [9:0] y0 = game_flip ? {2'd0, e_sy} : 10'd240 - {2'd0, e_sy};
wire       dbl = e_c0[0];
reg  [9:0] ya, yb;
reg        r_fy, r_dbl;
reg  [6:0] r_code;
wire [9:0] dya = {2'd0, ly} - ya, dyb = {2'd0, ly} - yb;
wire       hita = ~dya[9] & (dya < 10'd16), hitb = r_dbl & ~dyb[9] & (dyb < 10'd16);
wire [3:0] dyh = hita ? dya[3:0] : dyb[3:0];

// RAM B addresses per state
always_comb begin
    vb = 11'd0; ab = 11'd0; cb = 11'd0;
    case (rs)
        R_TILE:  begin vb = t_idx; ab = t_idx; cb = t_idx; end
        R_SA:    begin vb = {7'd0, sk}; ab = {7'd0, sk}; cb = {7'd0, sk}; end            // code / flips / sy
        R_SB:    begin vb = {7'd1, sk}; cb = {7'd1, sk}; end                             // sx / colour (+16)
        default: ;
    endcase
end

// sprite pixels: 2 clocks each (plane 0 byte, plane 1 byte); write in the clock the plane 1 byte arrives
wire [3:0] pi  = si[4:1];
wire [3:0] cg  = s_fx ? 4'd15 - pi : pi;
reg        d_v, d_pl;
reg  [2:0] d_c;
reg  [8:0] d_x;
reg  [7:0] b0;
always_comb begin
    if (rs == R_TILE) tile_a = {tcode[8:0], t_pxf[2], t_pyf};   // address of the pixel in stage 1
    else              tile_a = 13'd0;
end
assign spr_a = {si[0], s_code, s_row[3], cg[3], s_row[2:0]};
always_ff @(posedge clk) begin
    d_v  <= (rs == R_SPX) & ~si[5];
    d_pl <= si[0];
    d_c  <= cg[2:0];
    d_x  <= {1'b0, s_x} + {5'd0, pi};
    if (d_v & ~d_pl) b0 <= spr_d;
end
wire [1:0] spen = {b0[7 - d_c], spr_d[7 - d_c]};
wire       s_we = d_v & d_pl & ~d_x[8] & (spen != 2'd0);

assign lb_i.a_addr = {7'd0, pg, t2_v ? t2_x : d_x[7:0]};
assign lb_i.a_d    = t2_v ? {t2_col, tpen} : {s_col, spen};
assign lb_i.a_we   = t2_v | s_we;

always_ff @(posedge clk) begin
    if (!reset) rs <= R_IDLE;
    else if (line_start) begin
        rs <= R_TILE; tx <= 9'd0; pg <= ~vn[0]; ly <= crt_flip ? ~vn[7:0] : vn[7:0];
    end else case (rs)
        R_TILE: begin tx <= tx + 9'd1; if (tx == 9'd257) begin rs <= R_SA; sk <= 4'd0; end end
        R_SA:   rs <= R_SB;
        R_SB:   begin e_c0 <= vq; e_sy <= cq; e_fl <= aq; rs <= R_SC; end
        R_SC:   begin
                    s_x <= vq; s_col <= cq[5:0]; s_fx <= fx; r_fy <= fy; r_dbl <= dbl; r_code <= e_c0[7:1];
                    // double height: first half code at y0 -/+ 16 (flipped: +16), second half code + 1 at y0
                    ya <= dbl ? (game_flip ? y0 + 10'd16 : y0 - 10'd16) : y0;
                    yb <= y0;
                    rs <= R_SD;
                end
        R_SD:   if (hita | hitb) begin
                    s_code <= hita ? r_code : r_code + 7'd1;
                    s_row  <= r_fy ? 4'd15 - dyh : dyh;
                    si <= 6'd0; rs <= R_SPX;
                end else if (sk == 4'd15) rs <= R_IDLE;
                else begin sk <= sk + 4'd1; rs <= R_SA; end
        R_SPX:  begin
                    si <= si + 6'd1;
                    if (si == 6'd32) begin if (sk == 4'd15) rs <= R_IDLE; else begin sk <= sk + 4'd1; rs <= R_SA; end end
                end
        default: rs <= R_IDLE;
    endcase
end

endmodule
