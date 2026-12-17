// DES (ECB, single block) for NTLMv1 responses. Inputs and output are hex
// strings so no Term-list manipulation is needed here.

static const unsigned char DES_IP[] = {
58,50,42,34,26,18,10,2, 60,52,44,36,28,20,12,4,
62,54,46,38,30,22,14,6, 64,56,48,40,32,24,16,8,
57,49,41,33,25,17,9,1, 59,51,43,35,27,19,11,3,
61,53,45,37,29,21,13,5, 63,55,47,39,31,23,15,7};
static const unsigned char DES_FP[] = {
40,8,48,16,56,24,64,32, 39,7,47,15,55,23,63,31,
38,6,46,14,54,22,62,30, 37,5,45,13,53,21,61,29,
36,4,44,12,52,20,60,28, 35,3,43,11,51,19,59,27,
34,2,42,10,50,18,58,26, 33,1,41,9,49,17,57,25};
static const unsigned char DES_E[] = {
32,1,2,3,4,5, 4,5,6,7,8,9, 8,9,10,11,12,13, 12,13,14,15,16,17,
16,17,18,19,20,21, 20,21,22,23,24,25, 24,25,26,27,28,29, 28,29,30,31,32,1};
static const unsigned char DES_P[] = {
16,7,20,21,29,12,28,17, 1,15,23,26,5,18,31,10,
2,8,24,14,32,27,3,9, 19,13,30,6,22,11,4,25};
static const unsigned char DES_PC1[] = {
57,49,41,33,25,17,9, 1,58,50,42,34,26,18,
10,2,59,51,43,35,27, 19,11,3,60,52,44,36,
63,55,47,39,31,23,15, 7,62,54,46,38,30,22,
14,6,61,53,45,37,29, 21,13,5,28,20,12,4};
static const unsigned char DES_PC2[] = {
14,17,11,24,1,5, 3,28,15,6,21,10, 23,19,12,4,26,8, 16,7,27,20,13,2,
41,52,31,37,47,55, 30,40,51,45,33,48, 44,49,39,56,34,53, 46,42,50,36,29,32};
static const unsigned char DES_SHIFT[] = {1,1,2,2,2,2,2,2,1,2,2,2,2,2,2,1};
static const unsigned char DES_S[8][64] = {
{14,4,13,1,2,15,11,8,3,10,6,12,5,9,0,7, 0,15,7,4,14,2,13,1,10,6,12,11,9,5,3,8,
 4,1,14,8,13,6,2,11,15,12,9,7,3,10,5,0, 15,12,8,2,4,9,1,7,5,11,3,14,10,0,6,13},
{15,1,8,14,6,11,3,4,9,7,2,13,12,0,5,10, 3,13,4,7,15,2,8,14,12,0,1,10,6,9,11,5,
 0,14,7,11,10,4,13,1,5,8,12,6,9,3,2,15, 13,8,10,1,3,15,4,2,11,6,7,12,0,5,14,9},
{10,0,9,14,6,3,15,5,1,13,12,7,11,4,2,8, 13,7,0,9,3,4,6,10,2,8,5,14,12,11,15,1,
 13,6,4,9,8,15,3,0,11,1,2,12,5,10,14,7, 1,10,13,0,6,9,8,7,4,15,14,3,11,5,2,12},
{7,13,14,3,0,6,9,10,1,2,8,5,11,12,4,15, 13,8,11,5,6,15,0,3,4,7,2,12,1,10,14,9,
 10,6,9,0,12,11,7,13,15,1,3,14,5,2,8,4, 3,15,0,6,10,1,13,8,9,4,5,11,12,7,2,14},
{2,12,4,1,7,10,11,6,8,5,3,15,13,0,14,9, 14,11,2,12,4,7,13,1,5,0,15,10,3,9,8,6,
 4,2,1,11,10,13,7,8,15,9,12,5,6,3,0,14, 11,8,12,7,1,14,2,13,6,15,0,9,10,4,5,3},
{12,1,10,15,9,2,6,8,0,13,3,4,14,7,5,11, 10,15,4,2,7,12,9,5,6,1,13,14,0,11,3,8,
 9,14,15,5,2,8,12,3,7,0,4,10,1,13,11,6, 4,3,2,12,9,5,15,10,11,14,1,7,6,0,8,13},
{4,11,2,14,15,0,8,13,3,12,9,7,5,10,6,1, 13,0,11,7,4,9,1,10,14,3,5,12,2,15,8,6,
 1,4,11,13,12,3,7,14,10,15,6,8,0,5,9,2, 6,11,13,8,1,4,10,7,9,5,0,15,14,2,3,12},
{13,2,8,4,6,15,11,1,10,9,3,14,5,0,12,7, 1,15,13,8,10,3,7,4,12,5,6,11,0,14,9,2,
 7,11,4,1,9,12,14,2,0,6,10,13,15,3,5,8, 2,1,14,7,4,10,8,13,15,12,9,0,3,5,6,11}};

static void des_bits(const uint8_t* b, uint8_t* out) {
  for (int i = 0; i < 64; i++) out[i] = (b[i >> 3] >> (7 - (i & 7))) & 1;
}
static void des_perm(const uint8_t* in, const uint8_t* tab, int n, uint8_t* out) {
  for (int i = 0; i < n; i++) out[i] = in[tab[i] - 1];
}
static void des_keys(const uint8_t* key8, uint8_t sub[16][48]) {
  uint8_t kb[64], k56[56], c[17][28], d[17][28];
  des_bits(key8, kb); des_perm(kb, DES_PC1, 56, k56);
  for (int i = 0; i < 28; i++) { c[0][i] = k56[i]; d[0][i] = k56[28 + i]; }
  for (int r = 1; r <= 16; r++) {
    int s = DES_SHIFT[r - 1];
    for (int i = 0; i < 28; i++) {
      c[r][i] = c[r-1][(i + s) % 28];
      d[r][i] = d[r-1][(i + s) % 28];
    }
  }
  for (int r = 0; r < 16; r++) {
    uint8_t cd[56];
    for (int i = 0; i < 28; i++) { cd[i] = c[r+1][i]; cd[28 + i] = d[r+1][i]; }
    des_perm(cd, DES_PC2, 48, sub[r]);
  }
}
static void des_crypt(const uint8_t* key8, const uint8_t* block, uint8_t* out) {
  uint8_t sub[16][48]; des_keys(key8, sub);
  uint8_t bb[64], ip[64], L[17][32], R[17][32];
  des_bits(block, bb); des_perm(bb, DES_IP, 64, ip);
  for (int i = 0; i < 32; i++) { L[0][i] = ip[i]; R[0][i] = ip[32 + i]; }
  for (int r = 1; r <= 16; r++) {
    uint8_t er[48], sout[32], pf[32];
    des_perm(R[r-1], DES_E, 48, er);
    for (int i = 0; i < 48; i++) er[i] ^= sub[r-1][i];
    for (int i = 0; i < 8; i++) {
      int off = i * 6;
      int row = (er[off] << 1) | er[off + 5];
      int col = (er[off+1] << 3) | (er[off+2] << 2) | (er[off+3] << 1) | er[off+4];
      int v = DES_S[i][row * 16 + col];
      for (int j = 0; j < 4; j++) sout[i*4 + j] = (v >> (3 - j)) & 1;
    }
    des_perm(sout, DES_P, 32, pf);
    for (int i = 0; i < 32; i++) { L[r][i] = R[r-1][i]; R[r][i] = L[r-1][i] ^ pf[i]; }
  }
  uint8_t pre[64], fp[64];
  for (int i = 0; i < 32; i++) { pre[i] = R[16][i]; pre[32 + i] = L[16][i]; }
  des_perm(pre, DES_FP, 64, fp);
  for (int i = 0; i < 8; i++) out[i] = 0;
  for (int i = 0; i < 64; i++) if (fp[i]) out[i >> 3] |= 1 << (7 - (i & 7));
}

static int des_hexval(char c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  if (c >= 'A' && c <= 'F') return c - 'A' + 10;
  return -1;
}

Term crypto_des_encrypt_hex_run(Env e, Term* f, IoWork* w) {
  uint64_t kn = 0, bn = 0;
  char* kh = io_cstr(e, f[0], &kn);
  char* bh = io_cstr(e, f[1], &bn);
  uint8_t key[8] = {0}, block[8] = {0}, out[8];
  for (int i = 0; i < 8; i++) {
    int a = i * 2 < kn ? des_hexval(kh[i*2]) : -1;
    int b = i * 2 + 1 < kn ? des_hexval(kh[i*2+1]) : -1;
    if (a >= 0 && b >= 0) key[i] = (uint8_t)((a << 4) | b);
    a = i * 2 < bn ? des_hexval(bh[i*2]) : -1;
    b = i * 2 + 1 < bn ? des_hexval(bh[i*2+1]) : -1;
    if (a >= 0 && b >= 0) block[i] = (uint8_t)((a << 4) | b);
  }
  des_crypt(key, block, out);
  char res[17];
  static const char* HEX = "0123456789abcdef";
  for (int i = 0; i < 8; i++) {
    res[i*2] = HEX[out[i] >> 4];
    res[i*2+1] = HEX[out[i] & 15];
  }
  res[16] = 0;
  free(kh); free(bh);
  return io_str(e, res, 16);
}

static void __attribute__((constructor)) crypto_des_encrypt_hex_use(void) {
  io_eff(CID(Crypto.des_encrypt_hex), crypto_des_encrypt_hex_run);
}
