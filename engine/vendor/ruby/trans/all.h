#include "newline.c"
#include "big5.c"
#include "cesu_8.c"
#include "chinese.c"
#include "ebcdic.c"
#include "emoji.c"
#include "emoji_iso2022_kddi.c"
#include "emoji_sjis_docomo.c"
#include "emoji_sjis_kddi.c"
#include "emoji_sjis_softbank.c"
#include "escape.c"
#include "gb18030.c"
#include "gbk.c"
#include "iso2022.c"
#include "japanese.c"
#include "japanese_euc.c"
#include "japanese_sjis.c"
#include "korean.c"
#include "single_byte.c"
#include "utf8_mac.c"
#include "utf_16_32.c"

static void init_transcoders(void)
{
    Init_newline();
    Init_big5();
    Init_cesu_8();
    Init_chinese();
    Init_ebcdic();
    Init_emoji();
    Init_emoji_iso2022_kddi();
    Init_emoji_sjis_docomo();
    Init_emoji_sjis_kddi();
    Init_emoji_sjis_softbank();
    Init_escape();
    Init_gb18030();
    Init_gbk();
    Init_iso2022();
    Init_japanese();
    Init_japanese_euc();
    Init_japanese_sjis();
    Init_korean();
    Init_single_byte();
    Init_utf8_mac();
    Init_utf_16_32();
}
