# Bcrypt: the bcrypt password hash (Provos & Mazieres / OpenBSD) and the
# bcrypt_pbkdf key derivation used by OpenSSH, in pure Bend.
#
# Blowfish words are U32. The S-boxes are stored as 16 chunks of 16 words so a
# lookup walks at most 16 + 16 list cells (see sget), which keeps the key
# schedule affordable for Bend's normalizer. The P array and all S entries are
# the hex digits of pi, emitted programmatically (see p_init / s*_init).
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../bcrypto_sha512/Sha512.bend as S512
# Blowfish P array: the first 18 words of pi's hex digits.
def p_init() -> List<&2, U32>:
  [
    608135816, 2242054355, 320440878, 57701188,
    2752067618, 698298832, 137296536, 3964562569,
    1160258022, 953160567, 3193202383, 887688300,
    3232508343, 3380367581, 1065670069, 3041331479,
    2450970073, 2306472731]

# S-box 0: 16 chunks of 16 words (entry j is chunk j>>4, slot j&15).
def s0_init() -> List<&2, List<&2, U32>>:
  [
    [
      3509652390, 2564797868, 805139163, 3491422135,
      3101798381, 1780907670, 3128725573, 4046225305,
      614570311, 3012652279, 134345442, 2240740374,
      1667834072, 1901547113, 2757295779, 4103290238],
    [
      227898511, 1921955416, 1904987480, 2182433518,
      2069144605, 3260701109, 2620446009, 720527379,
      3318853667, 677414384, 3393288472, 3101374703,
      2390351024, 1614419982, 1822297739, 2954791486],
    [
      3608508353, 3174124327, 2024746970, 1432378464,
      3864339955, 2857741204, 1464375394, 1676153920,
      1439316330, 715854006, 3033291828, 289532110,
      2706671279, 2087905683, 3018724369, 1668267050],
    [
      732546397, 1947742710, 3462151702, 2609353502,
      2950085171, 1814351708, 2050118529, 680887927,
      999245976, 1800124847, 3300911131, 1713906067,
      1641548236, 4213287313, 1216130144, 1575780402],
    [
      4018429277, 3917837745, 3693486850, 3949271944,
      596196993, 3549867205, 258830323, 2213823033,
      772490370, 2760122372, 1774776394, 2652871518,
      566650946, 4142492826, 1728879713, 2882767088],
    [
      1783734482, 3629395816, 2517608232, 2874225571,
      1861159788, 326777828, 3124490320, 2130389656,
      2716951837, 967770486, 1724537150, 2185432712,
      2364442137, 1164943284, 2105845187, 998989502],
    [
      3765401048, 2244026483, 1075463327, 1455516326,
      1322494562, 910128902, 469688178, 1117454909,
      936433444, 3490320968, 3675253459, 1240580251,
      122909385, 2157517691, 634681816, 4142456567],
    [
      3825094682, 3061402683, 2540495037, 79693498,
      3249098678, 1084186820, 1583128258, 426386531,
      1761308591, 1047286709, 322548459, 995290223,
      1845252383, 2603652396, 3431023940, 2942221577],
    [
      3202600964, 3727903485, 1712269319, 422464435,
      3234572375, 1170764815, 3523960633, 3117677531,
      1434042557, 442511882, 3600875718, 1076654713,
      1738483198, 4213154764, 2393238008, 3677496056],
    [
      1014306527, 4251020053, 793779912, 2902807211,
      842905082, 4246964064, 1395751752, 1040244610,
      2656851899, 3396308128, 445077038, 3742853595,
      3577915638, 679411651, 2892444358, 2354009459],
    [
      1767581616, 3150600392, 3791627101, 3102740896,
      284835224, 4246832056, 1258075500, 768725851,
      2589189241, 3069724005, 3532540348, 1274779536,
      3789419226, 2764799539, 1660621633, 3471099624],
    [
      4011903706, 913787905, 3497959166, 737222580,
      2514213453, 2928710040, 3937242737, 1804850592,
      3499020752, 2949064160, 2386320175, 2390070455,
      2415321851, 4061277028, 2290661394, 2416832540],
    [
      1336762016, 1754252060, 3520065937, 3014181293,
      791618072, 3188594551, 3933548030, 2332172193,
      3852520463, 3043980520, 413987798, 3465142937,
      3030929376, 4245938359, 2093235073, 3534596313],
    [
      375366246, 2157278981, 2479649556, 555357303,
      3870105701, 2008414854, 3344188149, 4221384143,
      3956125452, 2067696032, 3594591187, 2921233993,
      2428461, 544322398, 577241275, 1471733935],
    [
      610547355, 4027169054, 1432588573, 1507829418,
      2025931657, 3646575487, 545086370, 48609733,
      2200306550, 1653985193, 298326376, 1316178497,
      3007786442, 2064951626, 458293330, 2589141269],
    [
      3591329599, 3164325604, 727753846, 2179363840,
      146436021, 1461446943, 4069977195, 705550613,
      3059967265, 3887724982, 4281599278, 3313849956,
      1404054877, 2845806497, 146425753, 1854211946]
  ]

# S-box 1: 16 chunks of 16 words (entry j is chunk j>>4, slot j&15).
def s1_init() -> List<&2, List<&2, U32>>:
  [
    [
      1266315497, 3048417604, 3681880366, 3289982499,
      2909710000, 1235738493, 2632868024, 2414719590,
      3970600049, 1771706367, 1449415276, 3266420449,
      422970021, 1963543593, 2690192192, 3826793022],
    [
      1062508698, 1531092325, 1804592342, 2583117782,
      2714934279, 4024971509, 1294809318, 4028980673,
      1289560198, 2221992742, 1669523910, 35572830,
      157838143, 1052438473, 1016535060, 1802137761],
    [
      1753167236, 1386275462, 3080475397, 2857371447,
      1040679964, 2145300060, 2390574316, 1461121720,
      2956646967, 4031777805, 4028374788, 33600511,
      2920084762, 1018524850, 629373528, 3691585981],
    [
      3515945977, 2091462646, 2486323059, 586499841,
      988145025, 935516892, 3367335476, 2599673255,
      2839830854, 265290510, 3972581182, 2759138881,
      3795373465, 1005194799, 847297441, 406762289],
    [
      1314163512, 1332590856, 1866599683, 4127851711,
      750260880, 613907577, 1450815602, 3165620655,
      3734664991, 3650291728, 3012275730, 3704569646,
      1427272223, 778793252, 1343938022, 2676280711],
    [
      2052605720, 1946737175, 3164576444, 3914038668,
      3967478842, 3682934266, 1661551462, 3294938066,
      4011595847, 840292616, 3712170807, 616741398,
      312560963, 711312465, 1351876610, 322626781],
    [
      1910503582, 271666773, 2175563734, 1594956187,
      70604529, 3617834859, 1007753275, 1495573769,
      4069517037, 2549218298, 2663038764, 504708206,
      2263041392, 3941167025, 2249088522, 1514023603],
    [
      1998579484, 1312622330, 694541497, 2582060303,
      2151582166, 1382467621, 776784248, 2618340202,
      3323268794, 2497899128, 2784771155, 503983604,
      4076293799, 907881277, 423175695, 432175456],
    [
      1378068232, 4145222326, 3954048622, 3938656102,
      3820766613, 2793130115, 2977904593, 26017576,
      3274890735, 3194772133, 1700274565, 1756076034,
      4006520079, 3677328699, 720338349, 1533947780],
    [
      354530856, 688349552, 3973924725, 1637815568,
      332179504, 3949051286, 53804574, 2852348879,
      3044236432, 1282449977, 3583942155, 3416972820,
      4006381244, 1617046695, 2628476075, 3002303598],
    [
      1686838959, 431878346, 2686675385, 1700445008,
      1080580658, 1009431731, 832498133, 3223435511,
      2605976345, 2271191193, 2516031870, 1648197032,
      4164389018, 2548247927, 300782431, 375919233],
    [
      238389289, 3353747414, 2531188641, 2019080857,
      1475708069, 455242339, 2609103871, 448939670,
      3451063019, 1395535956, 2413381860, 1841049896,
      1491858159, 885456874, 4264095073, 4001119347],
    [
      1565136089, 3898914787, 1108368660, 540939232,
      1173283510, 2745871338, 3681308437, 4207628240,
      3343053890, 4016749493, 1699691293, 1103962373,
      3625875870, 2256883143, 3830138730, 1031889488],
    [
      3479347698, 1535977030, 4236805024, 3251091107,
      2132092099, 1774941330, 1199868427, 1452454533,
      157007616, 2904115357, 342012276, 595725824,
      1480756522, 206960106, 497939518, 591360097],
    [
      863170706, 2375253569, 3596610801, 1814182875,
      2094937945, 3421402208, 1082520231, 3463918190,
      2785509508, 435703966, 3908032597, 1641649973,
      2842273706, 3305899714, 1510255612, 2148256476],
    [
      2655287854, 3276092548, 4258621189, 236887753,
      3681803219, 274041037, 1734335097, 3815195456,
      3317970021, 1899903192, 1026095262, 4050517792,
      356393447, 2410691914, 3873677099, 3682840055]
  ]

# S-box 2: 16 chunks of 16 words (entry j is chunk j>>4, slot j&15).
def s2_init() -> List<&2, List<&2, U32>>:
  [
    [
      3913112168, 2491498743, 4132185628, 2489919796,
      1091903735, 1979897079, 3170134830, 3567386728,
      3557303409, 857797738, 1136121015, 1342202287,
      507115054, 2535736646, 337727348, 3213592640],
    [
      1301675037, 2528481711, 1895095763, 1721773893,
      3216771564, 62756741, 2142006736, 835421444,
      2531993523, 1442658625, 3659876326, 2882144922,
      676362277, 1392781812, 170690266, 3921047035],
    [
      1759253602, 3611846912, 1745797284, 664899054,
      1329594018, 3901205900, 3045908486, 2062866102,
      2865634940, 3543621612, 3464012697, 1080764994,
      553557557, 3656615353, 3996768171, 991055499],
    [
      499776247, 1265440854, 648242737, 3940784050,
      980351604, 3713745714, 1749149687, 3396870395,
      4211799374, 3640570775, 1161844396, 3125318951,
      1431517754, 545492359, 4268468663, 3499529547],
    [
      1437099964, 2702547544, 3433638243, 2581715763,
      2787789398, 1060185593, 1593081372, 2418618748,
      4260947970, 69676912, 2159744348, 86519011,
      2512459080, 3838209314, 1220612927, 3339683548],
    [
      133810670, 1090789135, 1078426020, 1569222167,
      845107691, 3583754449, 4072456591, 1091646820,
      628848692, 1613405280, 3757631651, 526609435,
      236106946, 48312990, 2942717905, 3402727701],
    [
      1797494240, 859738849, 992217954, 4005476642,
      2243076622, 3870952857, 3732016268, 765654824,
      3490871365, 2511836413, 1685915746, 3888969200,
      1414112111, 2273134842, 3281911079, 4080962846],
    [
      172450625, 2569994100, 980381355, 4109958455,
      2819808352, 2716589560, 2568741196, 3681446669,
      3329971472, 1835478071, 660984891, 3704678404,
      4045999559, 3422617507, 3040415634, 1762651403],
    [
      1719377915, 3470491036, 2693910283, 3642056355,
      3138596744, 1364962596, 2073328063, 1983633131,
      926494387, 3423689081, 2150032023, 4096667949,
      1749200295, 3328846651, 309677260, 2016342300],
    [
      1779581495, 3079819751, 111262694, 1274766160,
      443224088, 298511866, 1025883608, 3806446537,
      1145181785, 168956806, 3641502830, 3584813610,
      1689216846, 3666258015, 3200248200, 1692713982],
    [
      2646376535, 4042768518, 1618508792, 1610833997,
      3523052358, 4130873264, 2001055236, 3610705100,
      2202168115, 4028541809, 2961195399, 1006657119,
      2006996926, 3186142756, 1430667929, 3210227297],
    [
      1314452623, 4074634658, 4101304120, 2273951170,
      1399257539, 3367210612, 3027628629, 1190975929,
      2062231137, 2333990788, 2221543033, 2438960610,
      1181637006, 548689776, 2362791313, 3372408396],
    [
      3104550113, 3145860560, 296247880, 1970579870,
      3078560182, 3769228297, 1714227617, 3291629107,
      3898220290, 166772364, 1251581989, 493813264,
      448347421, 195405023, 2709975567, 677966185],
    [
      3703036547, 1463355134, 2715995803, 1338867538,
      1343315457, 2802222074, 2684532164, 233230375,
      2599980071, 2000651841, 3277868038, 1638401717,
      4028070440, 3237316320, 6314154, 819756386],
    [
      300326615, 590932579, 1405279636, 3267499572,
      3150704214, 2428286686, 3959192993, 3461946742,
      1862657033, 1266418056, 963775037, 2089974820,
      2263052895, 1917689273, 448879540, 3550394620],
    [
      3981727096, 150775221, 3627908307, 1303187396,
      508620638, 2975983352, 2726630617, 1817252668,
      1876281319, 1457606340, 908771278, 3720792119,
      3617206836, 2455994898, 1729034894, 1080033504]
  ]

# S-box 3: 16 chunks of 16 words (entry j is chunk j>>4, slot j&15).
def s3_init() -> List<&2, List<&2, U32>>:
  [
    [
      976866871, 3556439503, 2881648439, 1522871579,
      1555064734, 1336096578, 3548522304, 2579274686,
      3574697629, 3205460757, 3593280638, 3338716283,
      3079412587, 564236357, 2993598910, 1781952180],
    [
      1464380207, 3163844217, 3332601554, 1699332808,
      1393555694, 1183702653, 3581086237, 1288719814,
      691649499, 2847557200, 2895455976, 3193889540,
      2717570544, 1781354906, 1676643554, 2592534050],
    [
      3230253752, 1126444790, 2770207658, 2633158820,
      2210423226, 2615765581, 2414155088, 3127139286,
      673620729, 2805611233, 1269405062, 4015350505,
      3341807571, 4149409754, 1057255273, 2012875353],
    [
      2162469141, 2276492801, 2601117357, 993977747,
      3918593370, 2654263191, 753973209, 36408145,
      2530585658, 25011837, 3520020182, 2088578344,
      530523599, 2918365339, 1524020338, 1518925132],
    [
      3760827505, 3759777254, 1202760957, 3985898139,
      3906192525, 674977740, 4174734889, 2031300136,
      2019492241, 3983892565, 4153806404, 3822280332,
      352677332, 2297720250, 60907813, 90501309],
    [
      3286998549, 1016092578, 2535922412, 2839152426,
      457141659, 509813237, 4120667899, 652014361,
      1966332200, 2975202805, 55981186, 2327461051,
      676427537, 3255491064, 2882294119, 3433927263],
    [
      1307055953, 942726286, 933058658, 2468411793,
      3933900994, 4215176142, 1361170020, 2001714738,
      2830558078, 3274259782, 1222529897, 1679025792,
      2729314320, 3714953764, 1770335741, 151462246],
    [
      3013232138, 1682292957, 1483529935, 471910574,
      1539241949, 458788160, 3436315007, 1807016891,
      3718408830, 978976581, 1043663428, 3165965781,
      1927990952, 4200891579, 2372276910, 3208408903],
    [
      3533431907, 1412390302, 2931980059, 4132332400,
      1947078029, 3881505623, 4168226417, 2941484381,
      1077988104, 1320477388, 886195818, 18198404,
      3786409000, 2509781533, 112762804, 3463356488],
    [
      1866414978, 891333506, 18488651, 661792760,
      1628790961, 3885187036, 3141171499, 876946877,
      2693282273, 1372485963, 791857591, 2686433993,
      3759982718, 3167212022, 3472953795, 2716379847],
    [
      445679433, 3561995674, 3504004811, 3574258232,
      54117162, 3331405415, 2381918588, 3769707343,
      4154350007, 1140177722, 4074052095, 668550556,
      3214352940, 367459370, 261225585, 2610173221],
    [
      4209349473, 3468074219, 3265815641, 314222801,
      3066103646, 3808782860, 282218597, 3406013506,
      3773591054, 379116347, 1285071038, 846784868,
      2669647154, 3771962079, 3550491691, 2305946142],
    [
      453669953, 1268987020, 3317592352, 3279303384,
      3744833421, 2610507566, 3859509063, 266596637,
      3847019092, 517658769, 3462560207, 3443424879,
      370717030, 4247526661, 2224018117, 4143653529],
    [
      4112773975, 2788324899, 2477274417, 1456262402,
      2901442914, 1517677493, 1846949527, 2295493580,
      3734397586, 2176403920, 1280348187, 1908823572,
      3871786941, 846861322, 1172426758, 3287448474],
    [
      3383383037, 1655181056, 3139813346, 901632758,
      1897031941, 2986607138, 3066810236, 3447102507,
      1393639104, 373351379, 950779232, 625454576,
      3124240540, 4148612726, 2007998917, 544563296],
    [
      2244738638, 2330496472, 2058025392, 1291430526,
      424198748, 50039436, 29584100, 3605783033,
      2429876329, 2791104160, 1057563949, 3255363231,
      3075367218, 3463963227, 1469046755, 985887462]
  ]
# ---------------------------------------------------------------- S-box access
# An S-box is 16 chunks of 16 words: entry j lives at chunk j >> 4, slot j & 15.
# Reads share the box (a + argument) and return only the word; writes sset
# rebuild it, so a box is touched at most 16 + 16 cells either way.

def get16(+xs: List<&2, U32>, i: Nat) -> U32:
  match xs:
    case Nil{}:
      0
    case Con{h, t}:
      match i:
        case 0n:
          h
        case 1n+p:
          get16(t, p)

def sget.go(+cs: List<&2, List<&2, U32>>, hi: Nat, lo: Nat) -> U32:
  match cs:
    case Nil{}:
      0
    case Con{c, rest}:
      match hi:
        case 0n:
          get16(c, lo)
        case 1n+p:
          sget.go(rest, p, lo)

def sget(+s: List<&2, List<&2, U32>>, +j: U32) -> U32:
  sget.go(s, U32.to_nat(U32.shrn(j, 4n)), U32.to_nat(U32.and(j, 15)))

def set16(xs: List<&2, U32>, i: Nat, v: U32, acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case Con{h, t}:
      match i:
        case 0n:
          B.append(List.reverse(&2, U32, acc), v <> t)
        case 1n+p:
          set16(t, p, v, h <> acc)

def sset.go(cs: List<&2, List<&2, U32>>, hi: Nat, lo: Nat, v: U32, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match cs:
    case Nil{}:
      List.reverse(&2, List<&2, U32>, acc)
    case Con{c, rest}:
      match hi:
        case 0n:
          List.append(&2, List<&2, U32>, List.reverse(&2, List<&2, U32>, acc), set16(c, lo, v, Nil{}) <> rest)
        case 1n+p:
          sset.go(rest, p, lo, v, c <> acc)

def sset(s: List<&2, List<&2, U32>>, +j: U32, +v: U32) -> List<&2, List<&2, U32>>:
  sset.go(s, U32.to_nat(U32.shrn(j, 4n)), U32.to_nat(U32.and(j, 15)), v, Nil{})

# ---------------------------------------------------------------- Blowfish core

type SBoxes is Data:
  SBoxes{s0: List<&2, List<&2, U32>>, s1: List<&2, List<&2, U32>>, s2: List<&2, List<&2, U32>>, s3: List<&2, List<&2, U32>>}

type Blf is Data:
  Blf{p: List<&2, U32>, s: SBoxes, l: U32, r: U32}

type Blk is Data:
  Blk{l: U32, r: U32}

def init_state() -> Blf:
  Blf{p_init(), SBoxes{s0_init(), s1_init(), s2_init(), s3_init()}, 0, 0}

def blk_l(+b: Blk) -> U32:
  match b:
    case Blk{+l, _}:
      l

def blk_r(+b: Blk) -> U32:
  match b:
    case Blk{_, +r}:
      r

# F(x) = ((S0[a] + S1[b]) ^ S2[c]) + S3[d], bytes of x from most significant.
def f_fn(+box: SBoxes, +x: U32) -> U32:
  match box:
    case SBoxes{+s0, +s1, +s2, +s3}:
      +a = U32.shrn(x, 24n)
      +b = U32.and(U32.shrn(x, 16n), 255)
      +c = U32.and(U32.shrn(x, 8n), 255)
      +d = U32.and(x, 255)
      U32.add(U32.xor(U32.add(sget(s0, a), sget(s1, b)), sget(s2, c)), sget(s3, d))

# The 16 Feistel rounds, following OpenBSD's Blowfish_encipher exactly:
#   Xl ^= P[0]; Xr ^= F(Xl) ^ P[1]; Xl ^= F(Xr) ^ P[2]; ...; Xl ^= F(Xr) ^ P[16]
#   out = (Xr ^ P[17], Xl)
def enc_go(fuel: Nat, +i: Nat, +odd: Bool, +st: Blf, +xl: U32, +xr: U32) -> Blk:
  match fuel:
    case 0n:
      match st:
        case Blf{+p, _, _, _}:
          Blk{U32.xor(xr, B.get(p, 17n)), xl}
    case 1n+f:
      match odd:
        case True{}:
          match st:
            case Blf{+p, +s, _, _}:
              enc_go(f, Nat.add(i, 1n), False{}, st, xl, U32.xor(xr, U32.xor(f_fn(s, xl), B.get(p, i))))
        case False{}:
          match st:
            case Blf{+p, +s, _, _}:
              enc_go(f, Nat.add(i, 1n), True{}, st, U32.xor(xl, U32.xor(f_fn(s, xr), B.get(p, i))), xr)

def blk_hex(+b: Blk) -> String:
  B.hex(B.append(B.u32_be(blk_l(b)), B.u32_be(blk_r(b))))

def encipher(+st: Blf, xl: U32, xr: U32) -> Blk:
  match st:
    case Blf{+p, _, _, _}:
      enc_go(16n, 1n, True{}, st, U32.xor(xl, B.get(p, 0n)), xr)

# ------------------------------------------------------------- key schedule
# Blowfish_expand0state / Blowfish_expandstate as one routine: xor the P array
# with the key stream, then rekey P and S by encrypting the running block,
# xoring `dw` (the salt stream, or zeros for expand0state) into it first.

def xor_p(xs: List<&2, U32>, +kw: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case Con{h, t}:
      match kw:
        case k <> kt:
          xor_p(t, kt, U32.xor(h, k) <> acc)
        case Nil{}:
          List.reverse(&2, U32, List.append(&2, U32, List.reverse(&2, U32, acc), h <> t))

# Store the encrypted block at P[2i], P[2i+1] and keep it as the running block.
def set_p2(st: Blf, +i: Nat, b: Blk) -> Blf:
  match st:
    case Blf{p, s, l, r}:
      match b:
        case Blk{+l2, +r2}:
          +p2 = B.set(p, Nat.mul(i, 2n), l2)
          Blf{B.set(p2, Nat.add(Nat.mul(i, 2n), 1n), r2), s, l2, r2}

def set_s0(st: Blf, +i: U32, b: Blk) -> Blf:
  match st:
    case Blf{p, s, l, r}:
      match s:
        case SBoxes{s0, s1, s2, s3}:
          match b:
            case Blk{+l2, +r2}:
              +s0a = sset(s0, i, l2)
              Blf{p, SBoxes{sset(s0a, U32.add(i, 1), r2), s1, s2, s3}, l2, r2}

def set_s1(st: Blf, +i: U32, b: Blk) -> Blf:
  match st:
    case Blf{p, s, l, r}:
      match s:
        case SBoxes{s0, s1, s2, s3}:
          match b:
            case Blk{+l2, +r2}:
              +s1a = sset(s1, i, l2)
              Blf{p, SBoxes{s0, sset(s1a, U32.add(i, 1), r2), s2, s3}, l2, r2}

def set_s2(st: Blf, +i: U32, b: Blk) -> Blf:
  match st:
    case Blf{p, s, l, r}:
      match s:
        case SBoxes{s0, s1, s2, s3}:
          match b:
            case Blk{+l2, +r2}:
              +s2a = sset(s2, i, l2)
              Blf{p, SBoxes{s0, s1, sset(s2a, U32.add(i, 1), r2), s3}, l2, r2}

def set_s3(st: Blf, +i: U32, b: Blk) -> Blf:
  match st:
    case Blf{p, s, l, r}:
      match s:
        case SBoxes{s0, s1, s2, s3}:
          match b:
            case Blk{+l2, +r2}:
              +s3a = sset(s3, i, l2)
              Blf{p, SBoxes{s0, s1, s2, sset(s3a, U32.add(i, 1), r2)}, l2, r2}

# Rekey the P array, 2 words per step.
def es3_go(fuel: Nat, +i: U32, +dw: List<&2, U32>, st: Blf) -> Blf:
  match fuel:
    case 0n:
      st
    case 1n+f:
      match dw:
        case Nil{}:
          st
        case d1 <> (d2 <> dt):
          match st:
            case Blf{+p, +s, +l, +r}:
              es3_go(f, U32.add(i, 2), dt,
                set_s3(Blf{p, s, l, r}, i, encipher(Blf{p, s, l, r}, U32.xor(l, d1), U32.xor(r, d2))))
        case _:
          st
def es2_go(fuel: Nat, +i: U32, +dw: List<&2, U32>, st: Blf) -> Blf:
  match fuel:
    case 0n:
      es3_go(128n, 0, dw, st)
    case 1n+f:
      match dw:
        case Nil{}:
          st
        case d1 <> (d2 <> dt):
          match st:
            case Blf{+p, +s, +l, +r}:
              es2_go(f, U32.add(i, 2), dt,
                set_s2(Blf{p, s, l, r}, i, encipher(Blf{p, s, l, r}, U32.xor(l, d1), U32.xor(r, d2))))
        case _:
          st
def es1_go(fuel: Nat, +i: U32, +dw: List<&2, U32>, st: Blf) -> Blf:
  match fuel:
    case 0n:
      es2_go(128n, 0, dw, st)
    case 1n+f:
      match dw:
        case Nil{}:
          st
        case d1 <> (d2 <> dt):
          match st:
            case Blf{+p, +s, +l, +r}:
              es1_go(f, U32.add(i, 2), dt,
                set_s1(Blf{p, s, l, r}, i, encipher(Blf{p, s, l, r}, U32.xor(l, d1), U32.xor(r, d2))))
        case _:
          st
def es0_go(fuel: Nat, +i: U32, +dw: List<&2, U32>, st: Blf) -> Blf:
  match fuel:
    case 0n:
      es1_go(128n, 0, dw, st)
    case 1n+f:
      match dw:
        case Nil{}:
          st
        case d1 <> (d2 <> dt):
          match st:
            case Blf{+p, +s, +l, +r}:
              es0_go(f, U32.add(i, 2), dt,
                set_s0(Blf{p, s, l, r}, i, encipher(Blf{p, s, l, r}, U32.xor(l, d1), U32.xor(r, d2))))
        case _:
          st
def ep_go(fuel: Nat, +i: Nat, +dw: List<&2, U32>, st: Blf) -> Blf:
  match fuel:
    case 0n:
      es0_go(128n, 0, dw, st)
    case 1n+f:
      match dw:
        case Nil{}:
          st
        case d1 <> (d2 <> dt):
          match st:
            case Blf{+p, +s, +l, +r}:
              ep_go(f, Nat.add(i, 1n), dt,
                set_p2(Blf{p, s, l, r}, i, encipher(Blf{p, s, l, r}, U32.xor(l, d1), U32.xor(r, d2))))

        case _:
          st
def expand(st: Blf, +kw: List<&2, U32>, +dw: List<&2, U32>) -> Blf:
  match st:
    case Blf{p, s, l, r}:
      ep_go(9n, 0n, dw, Blf{xor_p(p, kw, Nil{}), s, 0, 0})

# ------------------------------------------------------------- byte streams
# Blowfish_stream2word: big-endian 4-byte words, the byte stream cycling.

# Repeat `data` until it is at least n words (4n bytes) long.
def fill(fuel: Nat, +data: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      fill(f, data, B.append(data, acc))

def words_go(fuel: Nat, +bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      match bs:
        case Nil{}:
          List.reverse(&2, U32, acc)
        case b0 <> (b1 <> (b2 <> (b3 <> rest))):
          +w = U32.or(U32.shln(b0, 24n), U32.or(U32.shln(b1, 16n), U32.or(U32.shln(b2, 8n), b3)))
          words_go(f, rest, w <> acc)
        case _:
          List.reverse(&2, U32, acc)

def stream_words(+data: List<&2, U32>, +n: Nat) -> List<&2, U32>:
  +len = B.length(data)
  +need = Nat.mul(n, 4n)
  words_go(n, fill(Nat.add(Nat.div(need, len), 1n), data, Nil{}), Nil{})

# ---------------------------------------------------------------- EksBlowfish

def eks_loop(cost: Nat, +kwp: List<&2, U32>, +kws: List<&2, U32>, +zeros: List<&2, U32>, st: Blf) -> Blf:
  match cost:
    case 0n:
      expand(expand(st, kwp, zeros), kws, zeros)
    case 1n+p:
      +q = p
      +half = eks_loop(q, kwp, kws, zeros, st)
      eks_loop(q, kwp, kws, zeros, half)

# EksBlowfishSetup: initial expandstate(salt, key), then 2^cost times
# expand0state(key); expand0state(salt).
def eks_setup(+salt: List<&2, U32>, +key: List<&2, U32>, cost: Nat) -> Blf:
  +kwp = stream_words(key, 18n)
  +kws = stream_words(salt, 18n)
  +dws = stream_words(salt, 1042n)
  +zeros = List.replicate(U32, 1042n, 0)
  eks_loop(cost, kwp, kws, zeros, expand(init_state(), kwp, dws))

def eks_block_hex(+salt: List<&2, U32>, +key: List<&2, U32>, cost: Nat) -> String:
  blk_hex(encipher(eks_setup(salt, key, cost), 0, 0))

# ---------------------------------------------------------------- block loops

def push_block(b: Blk, acc: List<&2, U32>) -> List<&2, U32>:
  match b:
    case Blk{l, r}:
      r <> (l <> acc)

# Encrypt every 64-bit block of ws once (acc collects the result reversed).
def do_blocks(ws: List<&2, U32>, +st: Blf, acc: List<&2, U32>) -> List<&2, U32>:
  match ws:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case a <> (b <> t):
      do_blocks(t, st, push_block(encipher(st, a, b), acc))
    case _:
      List.reverse(&2, U32, acc)

def encrypt_n(fuel: Nat, +ws: List<&2, U32>, +st: Blf) -> List<&2, U32>:
  match fuel:
    case 0n:
      ws
    case 1n+f:
      encrypt_n(f, do_blocks(ws, st, Nil{}), st)

def be_bytes_go(ws: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match ws:
    case Nil{}:
      acc
    case Con{w, t}:
      be_bytes_go(t, B.append(acc, B.u32_be(w)))

def be_bytes(ws: List<&2, U32>) -> List<&2, U32>:
  be_bytes_go(ws, Nil{})

def le_bytes_go(ws: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match ws:
    case Nil{}:
      acc
    case Con{w, t}:
      le_bytes_go(t, B.append(acc, B.u32_le(w)))

def le_bytes(ws: List<&2, U32>) -> List<&2, U32>:
  le_bytes_go(ws, Nil{})

def words_of.go(bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case b0 <> (b1 <> (b2 <> (b3 <> rest))):
      +w = U32.or(U32.shln(b0, 24n), U32.or(U32.shln(b1, 16n), U32.or(U32.shln(b2, 8n), b3)))
      words_of.go(rest, w <> acc)
    case _:
      List.reverse(&2, U32, acc)

def words_of(bs: List<&2, U32>) -> List<&2, U32>:
  words_of.go(bs, Nil{})

# ---------------------------------------------------------------- bcrypt hash

# The standard bcrypt hash: 23-byte digest of the 24-byte ciphertext.
def bcrypt_digest(+password: List<&2, U32>, +salt: List<&2, U32>, cost: Nat) -> List<&2, U32>:
  +key = B.take(B.append(password, [0]), 72n)
  +st = eks_setup(salt, key, cost)
  +ws = encrypt_n(64n, words_of(B.ascii_bytes("OrpheanBeholderScryDoubt")), st)
  B.take(be_bytes(ws), 23n)

# bcrypt's own base64 alphabet: "./A-Za-z0-9", no padding.
def bc64_char(+n: U32) -> Char:
  Bool.pick(Char, U32.is_eq(n, 0), '.',
    Bool.pick(Char, U32.is_eq(n, 1), '/',
      Bool.pick(Char, U32.is_lt(n, 28), Char.from_u32(U32.add(n, 63)),
        Bool.pick(Char, U32.is_lt(n, 54), Char.from_u32(U32.add(n, 69)),
          Char.from_u32(U32.sub(n, 6))))))

def bc64.go(+xs: List<&2, U32>, acc: List<&2, Char>) -> String:
  match xs:
    case Nil{}:
      String.from_list(List.reverse(&2, Char, acc))
    case a <> t:
      match t:
        case Nil{}:
          String.from_list(List.reverse(&2, Char,
            bc64_char(U32.shln(U32.and(a, 3), 4n)) <> bc64_char(U32.shrn(a, 2n)) <> acc))
        case b <> t2:
          match t2:
            case Nil{}:
              String.from_list(List.reverse(&2, Char,
                bc64_char(U32.shln(U32.and(b, 15), 2n))
                <> bc64_char(U32.or(U32.shln(U32.and(a, 3), 4n), U32.shrn(b, 4n)))
                <> bc64_char(U32.shrn(a, 2n)) <> acc))
            case c <> t3:
              bc64.go(t3,
                bc64_char(U32.and(c, 63))
                <> bc64_char(U32.or(U32.shln(U32.and(b, 15), 2n), U32.shrn(c, 6n)))
                <> bc64_char(U32.or(U32.shln(U32.and(a, 3), 4n), U32.shrn(b, 4n)))
                <> bc64_char(U32.shrn(a, 2n)) <> acc)

def bc64(xs: List<&2, U32>) -> String:
  bc64.go(xs, Nil{})

def dec_digit(+n: Nat) -> Char:
  Char.from_u32(U32.add(48, U32.from_nat(n)))

def cost_text(+cost: Nat) -> String:
  String.from_list([dec_digit(Nat.div(cost, 10n)), dec_digit(Nat.mod(cost, 10n))])

# $2b$<cost>$<salt22><digest31>
def bcrypt_encode(+salt: List<&2, U32>, +cost: Nat, +digest: List<&2, U32>) -> String:
  "$2b$" ++ cost_text(cost) ++ "$" ++ bc64(salt) ++ bc64(digest)

def bcrypt_hash(+password: List<&2, U32>, +salt: List<&2, U32>, +cost: Nat) -> List<&2, U32> & String:
  +d = bcrypt_digest(password, salt, cost)
  (d, bcrypt_encode(salt, cost, d))

def bcrypt_string(+password: List<&2, U32>, +salt: List<&2, U32>, +cost: Nat) -> String:
  +d = bcrypt_digest(password, salt, cost)
  bcrypt_encode(salt, cost, d)

# ---------------------------------------------------------------- bcrypt_pbkdf
# OpenSSH's bcrypt_pbkdf: PBKDF2-shaped, with bcrypt as the PRF over SHA-512
# digests, 32-byte blocks, and the output bytes shuffled across blocks.

def pb_loop(fuel: Nat, +kwp: List<&2, U32>, +kws: List<&2, U32>, +zeros: List<&2, U32>, st: Blf) -> Blf:
  match fuel:
    case 0n:
      st
    case 1n+f:
      pb_loop(f, kwp, kws, zeros, expand(expand(st, kws, zeros), kwp, zeros))

# bcrypt_hash as used by bcrypt_pbkdf: 32-byte output, 64 rekey rounds.
def pb_hash(+sha2pass: List<&2, U32>, +sha2salt: List<&2, U32>) -> List<&2, U32>:
  +kwp = stream_words(sha2pass, 18n)
  +kws = stream_words(sha2salt, 18n)
  +dws = stream_words(sha2salt, 1042n)
  +zeros = List.replicate(U32, 1042n, 0)
  +st0 = expand(init_state(), kwp, dws)
  +st = pb_loop(64n, kwp, kws, zeros, st0)
  le_bytes(encrypt_n(64n, words_of(B.ascii_bytes("OxychromaticBlowfishSwatDynamite")), st))

def pb_rounds(fuel: Nat, +out: List<&2, U32>, +tmp: List<&2, U32>, +sha2pass: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      out
    case 1n+f:
      +next = pb_hash(sha2pass, S512.sha512(tmp))
      pb_rounds(f, B.xor(out, next), next, sha2pass)

# Write the bytes of `out` at positions i*stride + count.
def pb_dist(xs: List<&2, U32>, +i: Nat, +stride: Nat, +count: Nat, key: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      key
    case Con{h, t}:
      pb_dist(t, Nat.add(i, 1n), stride, count, B.set(key, Nat.add(Nat.mul(i, stride), count), h))

def pb_blocks(fuel: Nat, +count: Nat, +keylen: Nat, +stride: Nat, +amt0: Nat, +origlen: Nat, +sha2pass: List<&2, U32>, +salt: List<&2, U32>, +rounds: Nat, key: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      key
    case 1n+f:
      match keylen:
        case 0n:
          key
        case 1n+_:
          +countsalt = B.append(salt, B.u32_be(U32.from_nat(count)))
          +tmp0 = pb_hash(sha2pass, S512.sha512(countsalt))
          +out = pb_rounds(Nat.sub(rounds, 1n), tmp0, tmp0, sha2pass)
          +amt = Nat.min(amt0, keylen)
          +written = Nat.min(amt, Nat.div(Nat.add(Nat.sub(origlen, count), stride), stride))
          pb_blocks(f, Nat.add(count, 1n), Nat.sub(keylen, written), stride, amt0, origlen, sha2pass, salt, rounds, pb_dist(B.take(out, written), 0n, stride, Nat.sub(count, 1n), key))

def bcrypt_pbkdf(+password: List<&2, U32>, +salt: List<&2, U32>, +rounds: Nat, +dklen: Nat) -> List<&2, U32>:
  +sha2pass = S512.sha512(password)
  +stride = Nat.div(Nat.add(dklen, 31n), 32n)
  +amt0 = Nat.div(Nat.add(dklen, Nat.sub(stride, 1n)), stride)
  pb_blocks(dklen, 1n, dklen, stride, amt0, dklen, sha2pass, salt, rounds, B.zeros(dklen))
