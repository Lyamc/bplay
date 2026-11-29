import Base
import ../../../networking/bnet/bnet_smb/util.bend as U
import ../../../networking/bnet/bnet_smb/crypto.bend as C

def chk(name: String, got: List<&2, U32>, +want: String) -> IO(Unit):
  do IO<Unit>:
    +g : String = U.hex(got)
    IO.print(Bool.pick(String, String.eq(g, want), "PASS ", "FAIL ") ++ name ++ " got=" ++ g ++ " want=" ++ want)

def chks(name: String, +got: String, +want: String) -> IO(Unit):
  IO.print(Bool.pick(String, String.eq(got, want), "PASS ", "FAIL ") ++ name ++ " got=" ++ got ++ " want=" ++ want)

def ntlm_tests() -> IO(Unit):
  do IO<Unit>:
    +nthash : List<&2, U32> = C.md4(U.utf16le("Password"))
    chk("nt hash", nthash, "a4f49c406510bdcab6824ee7c30fd852")
    +ntowfv2 : List<&2, U32> = C.hmac_md5(nthash, U.utf16le("UserDomain"))
    chk("ntowfv2", ntowfv2, "0ad3d06f8abe9bb780d3f27ca4cfc95f")
    +ti : List<&2, U32> = U.unhex("02000c0044006f006d00610069006e0001000c005300650072007600650072000400160064006f006d00610069006e002e0063006f006d00030028007300650072007600650072002e0064006f006d00610069006e002e0063006f006d000500160064006f006d00610069006e002e0063006f006d0007000800000000000000000000000000")
    +blob : List<&2, U32> = U.concat_bytes([[1, 1], C.zeros(6n), C.zeros(8n), C.zeros(4n), ti])
    +proof : List<&2, U32> = C.hmac_md5(ntowfv2, U.concat_bytes([U.unhex("0123456789abcdef"), blob]))
    chk("ntproofstr", proof, "566b1250ce8ad30ef00e09792beebeb7")
    chk("session base key", C.hmac_md5(ntowfv2, proof), "4c592922da0e41954102c33d3459fc5d")
    chk("smb3 kdf", C.kdf_hmac_sha256(U.unhex("0c868a403bfd7a93a3001ef22ef02e3f"), U.concat_bytes([U.utf8("SMB2AESCMAC"), [0]]), U.concat_bytes([U.utf8("SmbSign"), [0]])), "fb5835462ffac7c254a63b5efb173438")

def main() -> IO(Unit):
  do IO<Unit>:
    chk("md5 empty", C.md5(U.utf8("")), "d41d8cd98f00b204e9800998ecf8427e")
    chk("md5 a", C.md5(U.utf8("a")), "0cc175b9c0f1b6a831c399e269772661")
    chk("md5 abc", C.md5(U.utf8("abc")), "900150983cd24fb0d6963f7d28e17f72")
    chk("md5 digest", C.md5(U.utf8("message digest")), "f96b697d7cb7938d525a2f31aaf161d0")
    chk("md5 alpha", C.md5(U.utf8("abcdefghijklmnopqrstuvwxyz")), "c3fcd3d76192e4007dfb496cca67e13b")
    chk("md5 long", C.md5(U.utf8("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")), "d174ab98d277d9f5a5611c2c9f419d9f")
    chk("md4 empty", C.md4(U.utf8("")), "31d6cfe0d16ae931b73c59d7e0c089c0")
    chk("md4 a", C.md4(U.utf8("a")), "bde52cb31de33e46245e05fbdbd6fb24")
    chk("md4 abc", C.md4(U.utf8("abc")), "a448017aaf21d8525fc10ae87aa6729d")
    chk("md4 digest", C.md4(U.utf8("message digest")), "d9130a8164549fe818874806e1c7014b")
    chk("hmac-md5 rfc1", C.hmac_md5(U.unhex("0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b"), U.utf8("Hi There")), "9294727a3638bb1c13f48ef8158bfc9d")
    chk("hmac-md5 rfc2", C.hmac_md5(U.utf8("Jefe"), U.utf8("what do ya want for nothing?")), "750c783e6ab0b503eaa86e310a5db738")
    chk("sha256 empty", C.sha256(U.utf8("")), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    chk("sha256 abc", C.sha256(U.utf8("abc")), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    chk("sha256 448", C.sha256(U.utf8("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")), "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    chk("hmac-sha256 rfc2", C.hmac_sha256(U.utf8("Jefe"), U.utf8("what do ya want for nothing?")), "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843")
    chk("aes128 fips", C.aes_encrypt_block(U.unhex("000102030405060708090a0b0c0d0e0f"), U.concat_bytes([U.unhex("0011223344556677"), U.unhex("8899aabbccddeeff")])), "69c4e0d86a7b0430d8cdb78070b4c55a")
    chk("cmac empty", C.cmac(U.unhex("2b7e151628aed2a6abf7158809cf4f3c"), U.utf8("")), "bb1d6929e95937287fa37d129b756746")
    chk("cmac 16", C.cmac(U.unhex("2b7e151628aed2a6abf7158809cf4f3c"), U.unhex("6bc1bee22e409f96e93d7e117393172a")), "070a16b46b4d4144f79bdd9dd04a287c")
    chk("cmac 40", C.cmac(U.unhex("2b7e151628aed2a6abf7158809cf4f3c"), U.unhex("6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e5130c81c46a35ce411")), "dfa66747de9ae63030ca32611497c827")
    chk("cmac 64", C.cmac(U.unhex("2b7e151628aed2a6abf7158809cf4f3c"), U.unhex("6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e5130c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710")), "51f0bebf7e3b9d92fc49741779363cfe")
    chk("md5 a1000", C.md5(U.utf8(String.repeat("a", 1000n))), "cabe45dcc9ae5b66ba86600cca6b8ba8")
    chk("sha a1000", C.sha256(U.utf8(String.repeat("a", 1000n))), "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3")
    chk("md5 abc200", C.md5(U.utf8(String.repeat("abc", 200n))), "d3b8a5b30b87b3278aafed8f350b9e6d")
    chk("sha abc200", C.sha256(U.utf8(String.repeat("abc", 200n))), "1318642cb851c27771f76b674b229a3e49b577f6ed728e2beef0c27c38602d35")
    chk("hmac long key", C.hmac_sha256(U.utf8(String.repeat("k", 100n)), U.utf8("msg")), "bd56a1782c2830e8abc6ed866a57a1230661e650b84c62f7ee3accc5fa5af491")
    ntlm_tests()
    chks("b64 Man", U.base64(U.utf8("Man")), "TWFu")
    chks("b64 Ma", U.base64(U.utf8("Ma")), "TWE=")
    chks("b64 M", U.base64(U.utf8("M")), "TQ==")
    chks("b64 pleasure", U.base64(U.utf8("any carnal pleasure.")), "YW55IGNhcm5hbCBwbGVhc3VyZS4=")
    chks("b64 000102", U.base64([0, 1, 2]), "AAEC")
    chk("utf16 User", U.utf16le("User"), "5500730065007200")
    chks("utf16 roundtrip", U.decode_utf16le(U.utf16le("hello world")), "hello world")
    chk("utf16 emoji", U.utf16le("a😀b"), "61003dd800de6200")
    chks("utf16 emoji rt", U.decode_utf16le(U.utf16le("a😀b")), "a😀b")
    chks("u64 zero", U.u64_show(0, 0), "0")
    chks("u64 small", U.u64_show(123456789, 0), "123456789")
    chks("u64 2^32", U.u64_show(0, 1), "4294967296")
    chks("u64 max", U.u64_show(4294967295, 4294967295), "18446744073709551615")
    chks("u64 add carry", U.u64_show_p(U.u64_add(4294967295, 0, 1, 0)), "4294967296")
    chks("u64 sub borrow", U.u64_show_p(U.u64_sub(0, 1, 1, 0)), "4294967295")