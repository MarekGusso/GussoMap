-- Gusso Map: maps of Forever's own raids, which the game has none of (Hyjal Summit, The Barrow Deeps): drawn for
-- Gusso Map from the raids' own ground, walls and water (tools/raidmaps), on paper, as the game's dungeon maps look.
-- North up; each lies where the raid does, to a yard (x north, y west), so you're on it where you are.
--   ns.RaidMaps[instance mapID] = {
--     z = { lowest, highest } (yards: where you can stand)
--     find = { { x0, y0, x1, y1, height, how far from it, subs = { the game's names for the places in this part },
--       ground = { x, y (the north-west corner), a cell's side (yards), cells across, height, height a step, cells } },
--       ... }: where in the world the raid is, part by part (its parts may lie far apart), the one you're mostly in
--       first - what finding you there goes by (Sight.lua). ground: how high the ground lies, a letter a cell, row by
--       row from the north, from the west on (a space: nothing to stand on; # the height given, then a step a letter,
--       \ left out)
--     floors = { { name, picture (Media\Raids), x0, y0, x1, y1 (the box of the world it shows), names = { { a place's
--       name, x, y, size }, ... }, title = { text, u, v } (0..1 on the picture), subs = { the game's names for places
--       only this floor has }, aka = { names other maps have for it } }, ... }
--     at = function(x, y, z, last) -> the floor a place is on (z nil: its height not known; last: the floor you
--       were on, kept where it's near the line between two)
--     links = { { floor, x, y, the floor it leads to, side of its label }, ... } }

local _, ns = ...

-- (a height on this side of a line, or not: the side it was on kept within some yards of it)
local function below(z, line, was, room)
  if was then return z < line + room end
  return z < line - room
end

ns.RaidMaps = {
  [2981] = { -- Hyjal Summit: the summit, the Undergrove under it, the room beneath the Rootspire; the last fight far off,
    -- on the crown of the great tree
    z = { 268, 1432 },
    find = {
      -- the summit
      { -5890, 3730, -4570, 5590, 1165, 90, subs = { "The Rootspire", "Verdant Labyrinth", "Avuuna's Nest", "Southern Peaks", "The Undergrove" },
        ground = { -4570, 5590, 30, 62, 1065, 4.1, table.concat({
          "                                  '                           ",
          "                        55    %$$$+                           ",
          "                      5345  $$$$$$**,                         ",
          "                      4334  $$$$$$ ,,,                        ",
          "                       333  $$$$$$  ,,0                       ",
          "                      5332  $$$$$$    11                      ",
          "                     87440  %$$$$#     111          >         ",
          "                      876.,'%$$$$    111111      =<<<         ",
          "                      :99+*)'%        11111      ;;;<         ",
          "                      <;;++             1111    ::9:;         ",
          "                      >>=       69       111    98::;         ",
          "                       @@     5556 222  4311    88 ;;<        ",
          "                      CBCE    55543222 3331167 778 =<=        ",
          "                      DCCEF   644222223333211677677=>>   B    ",
          "                  AACCCCCDD   7542222223331126766788??@AABBB  ",
          "             59;;<@@BCC  CCCB 7652322233311136666788@@@AABBB  ",
          "            24:;;=@@CCC  CCCA:7652322223311136666789BAAAAABB  ",
          "            3    >? DDCCCDE >=7652322223455467766788    BBBB  ",
          "                =<<@@ DCCE  ?   53222223655567776777     A    ",
          "                726?BDCCC      5432222237555577677            ",
          "                8-8FFEDCC    @   3   2226555  76              ",
          "               @@>EEFHIILM  AA        995555  77              ",
          "                A@FE HJKLM  @@??;;; 8887555                   ",
          "              UVTRQQQQOMLLGH??@?<;<<7777656                   ",
          "              VWRQQQQQONNKFCCAA     7888                      ",
          "              `_^QQQQQPPOHHCDC        9:                      ",
          "              a_^^QQQPRS ICC                                  ",
          "              ba]] QRQRS CCD                                  ",
          "             ``_ZWWVUSR  CCE                                  ",
          "             `cd WSSVUUIIDE                                   ",
          "           v eee  SSSSSII                                     ",
          "       zy  utefggf     J                                      ",
          "     xyyxwussdfffe                                            ",
          "     xxxxwvqrbbccd                                            ",
          "     xxyxxopeffded                                            ",
          "      yyymnnffffffh                                           ",
          "        llnnffffff                                            ",
          "        lkmmfffff                                             ",
          "        kkkkhffgg                                             ",
          "        jjjihi                                                ",
          "        jjjji                                                 ",
          "         jii                                                  ",
          "                                                              ",
          "                                                              ",
        }) } },
      -- the Undergrove
      { -5620, 3590, -4570, 4790, 400, 80, subs = { "The Undergrove", "The Sunken Monolith", "Hyjal Caverns", "Burial Chamber" }, ground = { -4570, 4790, 30, 40, 276, 2.1, table.concat({
          "                                               %                                ",
          "      )'%%'                                  .*('())                            ",
          "   420-+++(**(                             5420.,*)(*)(                         ",
          "   66420,*'&&)))*+                         97641.+00%&)))+/                     ",
          "   <<:741/*'#%((*44'                       B@>;740-)8'+.026                     ",
          "   HEB>;63/,V,97769                        MJHB=863VVV578<                      ",
          "   iLJD?:986V758:                           LJFB>888:888 uu                     ",
          "     hKGDDC?88::uvz                          mjNMKGCA?=<vx{{zw                  ",
          "      rqmOJEfl     zyuq                         rokh q     wv on                ",
          "          r       wut  ll     LN                           usq kkl    89        ",
          "                     okill   988X                             if   R:88:?       ",
          "                       c^WTR979>BP                              ZUSR88:=CRSSQSU ",
          "                         SRD88:;RTQQQQSV                          766:<RRQQQQQQQ",
          "                          5249RRRQQQQQQQ                          /25:RRRQQQQQQQ",
          "                          ./4KRRRSQQQQQS                          ./3G  RRSSQSS ",
          "                         ,..2                                     .6.03         ",
          "                          +,-02                                    -02          ",
          "                            33          ",
        }) } },
      -- the Emerald Antechamber
      { -5170, 4850, -4965, 5150, 1045, 30, subs = { "The Rootspire", "Emerald Antechamber" }, ground = { -4965, 5150, 15, 20, 1021, 1, table.concat({
          "   NP                   947777<<          6$$$8888:JS       =8$$$%8888:?E        4$$%%%8889=CJQW`eee",
          "72$%%%%8889<AJOV_eee 9%%%%%8889=DIPV`eeeL96%%%88889<Fs   f  UI?7$788877<        UQ >>>788f<F        ",
          "                                                                                ",
        }) } },
      -- the Dreambound Pinnacle
      { -4845, 14222, -4741, 14326, 917, 6, subs = { "Dreambound Pinnacle" } },
    },
    floors = {
      { "Hyjal Summit", "HyjalSummit", -5867.66, 3617, -4488, 5687, title = { "Hyjal Summit", 0.745, 0.835 },
        names = { { "The Rootspire", -4983, 4870 }, { "Verdant Labyrinth", -5205, 4440 }, { "Avuuna's Nest", -4945, 3800 }, { "Southern Peaks", -5385, 4900 } } },
      { "The Undergrove", "HyjalUndergrove", -5671.72, 3301.5, -4522, 5026.5, title = { "The Undergrove", 0.735, 0.185 },
        names = { { "The Sunken Monolith", -5030, 4440 }, { "Hyjal Caverns", -5070, 3975 }, { "Burial Chamber", -5497, 3695 } },
        subs = { "The Sunken Monolith", "Hyjal Caverns", "Burial Chamber" } },
      { "Emerald Antechamber", "HyjalAntechamber", -5180.94, 4818, -4925, 5202, title = { "Emerald Antechamber", 0.70, 0.86 },
        names = { { "The Rootspire", -5008, 4872 } }, subs = { "Emerald Antechamber" } },
      { "Dreambound Pinnacle", "HyjalPinnacle", -4880.56, 14141.7, -4704.6, 14405.7, title = { "Dreambound Pinnacle", 0.5, 0.935 },
        names = {}, subs = { "Dreambound Pinnacle" } },
    },
    at = function(x, y, z, last)
      if y > 9000 then return 4 end
      if not z then return last and last < 4 and last or 1 end
      if below(z, 800, last == 2, 60) then return 2 end
      -- (under the Rootspire, down its shaft: the ground over it is higher)
      if x > -5215 and x < -4920 and y > 4825 and y < 5205 and below(z, 1112, last == 3, 6) then return 3 end
      return 1
    end,
    links = {
      { 1, -4783, 4545, 2, "top" },          -- the pit
      { 1, -5118, 4870, 3, "bottom" },       -- down in the Rootspire
      { 2, -4783, 4545, 1, "top" },
      { 3, -5050, 4860, 1, "bottom" },
      { 3, -5049, 5112, 4, "bottom" },       -- past Nythus
    },
  },
  [3052] = { -- The Barrow Deeps: the caves; the prison under them, the Shadow Expanse beyond it
    z = { 523, 738 },
    find = {
      -- the caves
      { 130, -90, 1300, 790, 640, 50, subs = { "Silken Hollow", "Fungi Forest", "Lucent Grotto", "Shimmering Cavern", "Blackmaw Den",
        "Lair of the Seer" }, ground = { 1300, 790, 20, 44, 528, 2, table.concat({
          "                                                                   $$$$                 ",
          "                      &$$$$'                                 LLL  %$$$#$$               ",
          "z           MMM  LLL  $$$$###               wvt         MMMMLLL   '$$$##                ",
          "  ts     NN MMMLLLLL B@$$$##                  sroo   NNNMLLLLLLHEB@##$<<   ::           ",
          "  nmno   NNMLLLLLLJGEC$##$<<  ::::            oonpp    NMLLLLKIFEC$###5<<<:::::         ",
          "  o  no     NMLLKJHFDC&###<<<<;;;:;              mm    ONMLLKJ FDCB#-==<<< <;;          ",
          "      l  fedOMLLLL   CA@?=<< @?>==                fefff_SNLLLL   BA@?=<  A@@??          ",
          "      hffff]ZOMLLL    A@?=   CBB                    fffYYMMLLL     @     GEEK           ",
          "        ffYYLLLLL            JHIJLPQ                YYYY LLL             JJJKLPRR       ",
          "         YYY       SSS   HJJJKKLL SRR                 XXW     SSSS HHHIJJKLL UTTU       ",
          "          XWWWWV  SSS  HHGGG STVVVVVVV                  WWWVUTSSS  IHGFFJTUWYZWWX       ",
          "            WWWVUTSSS    FFEEGVXY[[YZZ[[                   V  SSS   HGEEEEXYZ[[[[[[[[[  ",
          "                 TSSQNLJHGEEDDYF[[[[[[[[[[                  TSSOJJKJHGFEDEDD  [[[[[[[[[ ",
          "                SSSSJJKIIGFEDEDD  [[[[[[[[[                SSSJJJJKJIHFEEDEZ[[[[[[[[[[[ ",
          "             WVTSJJJJJKJIGFFEDEYZ[[[[[[[[[              WVUUPNJJJKKJJIIHFFFXZ[[ZZZ[[[[  ",
          "             UUUUPJJJKKKL    UVWYYXXXZ [               VVUUUUSOKL  II    UUW  XXWUU     ",
          "           VUUUUU OM   HH   VV     VUUUU               WWUUUV   NKIHHL  VVV    UUTT     ",
          "        [[]ZYWVV    MLJHI   VVV RRR SSS          ]]_^]][Z       NOQQ   TUUVRRRRRSS      ",
          "    _^^^^^           OPQQRTTUUU QQRSSU         a`__^^_              RRSTUUTTPP          ",
          "   a`____`              SRRSTTTTPPPQU           ``_`a              SRSSRSSSSOOOOVV      ",
          "    `_`ace           TSRS TSSSSSNONRWZ          b``ade           QQSS SSSS NNNXXX]      ",
          "     cbcef          OOOOQ  QQQ NMM XY  s[[       ee             PONMN  QQQQ LL XY [[[[hr",
          "                       MMMMQQQQKLLYYY_[[[[[r                      MMMMNN   KKL ZZZ[Z[[[ ",
          "                      KMMMMNG JJJK  `[[[[[s                      JBBMMEEFGIIJK      a   ",
          "                      BBDEFFGHI                                     EEGIQ               ",
          "                        IFRQR                                       NGQRRSUXX           ",
          "                         PQ STUWXX                                           XX         ",
          "                              WWWXX                                      YUTUWX         ",
          "                             [VUV                                         WW            ",
          "                                            ",
        }) } },
      -- the prison, the Shadow Expanse
      { 520, -520, 1400, 180, 548, 25, subs = { "Vor'danaar Prison", "Enfeeblement Chamber", "Prison of Desire", "Betrayer's Cell",
        "Vault of Chains", "Seat of the Raven", "The Shadow Expanse" }, ground = { 1400, 180, 20, 35, 523, 1, table.concat({
          "                            666666                             666666                             6666669",
          "                            666666                             6666669                            666666 ",
          "                              668                                666                                666  ",
          "                                                                                                         ",
          "                                                                                                     6   ",
          "                             96666                             666666                             966666W",
          "           $$$$$$  $        666665W           $$$$$$ $$         /'$(0            $$$$$$$$$$$       -%$*  ",
          "           $$$$$$$$$$$         $              $$$$$$ $$%$                        $$$$$$   22             ",
          "                    <<                                 ><_                     ><< <<  <<<<<<<<      $   ",
          "        <<<<><<<<<<<<<<<<<    $$$          <<<<<<<<<<<<<<<<<<    $$$   k      <<<<<<<<<<<<<<<<<<>   $$$  ",
          "kkkh^SH?<<<<<<<<<<<<<<<<<<<<6*$$   kkkh]SH><<<<<<<<<<<<<<<<<<<<7($$   kkk      ><<<<<><<<<<<<<<<>        ",
          "        <<<<<<<<<<<<<<<<<<                 <<<<?<<<<<<<<<<<<<                  <<< <<  <<<<<<<<          ",
          "                    ?<                                 <<                                 25             ",
          "            $$$$$ $$'%                         $$$$$$$$$$                         $$$$$$$$$$             ",
          "            $$$$$$$$                              &  $$               ",
        }) } },
    },
    floors = {
      { "The Barrow Deeps", "BarrowDeeps", 75.3, -572.5, 1305, 1272.5, title = { "The Barrow Deeps", 0.21, 0.86 },
        names = { { "Silken Hollow", 1236, 132 }, { "Fungi Forest", 973, 405 }, { "Lucent Grotto", 1028, 8 },
          { "Shimmering Cavern", 716, 712 }, { "Blackmaw Den", 330, 520 }, { "Lair of the Seer", 325, -45 } },
        subs = { "Silken Hollow", "Fungi Forest", "Lucent Grotto", "Shimmering Cavern", "Blackmaw Den", "Lair of the Seer" },
        aka = { "Barrow Deeps" } },
      { "Vor'danaar Prison", "BarrowPrison", 467.24, -1018.5, 1457, 466.5, title = { "Vor'danaar Prison", 0.80, 0.87 },
        names = { { "Enfeeblement Chamber", 1062, 2 }, { "Prison of Desire", 508, -20 }, { "Betrayer's Cell", 838, -247, 0.85 },
          { "Vault of Chains", 1334, -610 }, { "Seat of the Raven", 943, -585 }, { "The Shadow Expanse", 1168, -585 } },
        subs = { "Vor'danaar Prison", "Enfeeblement Chamber", "Prison of Desire", "Betrayer's Cell", "Vault of Chains", "Seat of the Raven",
          "The Shadow Expanse" }, aka = { "The Shadow Expanse" } },
    },
    at = function(x, y, z, last)
      -- (the caves reach nowhere further east than this but by the seer's, far to the south)
      if x > 500 and y < -68 then return 2 end
      -- (the stairs down, and the rooms under the crystals)
      if x > 670 and x < 900 and y < 172 then
        if not z then return last or 1 end
        return below(z, 604, last == 2, 4) and 2 or 1
      end
      return 1
    end,
    links = { { 1, 779, 133, 2, "bottom" }, { 2, 779, 150, 1, "top" } },
  },
}
