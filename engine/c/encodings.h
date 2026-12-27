/* Written by vendor/ruby/update.rb. Do not edit. */
extern OnigEncodingDeclare(ASCII);
extern OnigEncodingDeclare(UTF_8);
extern OnigEncodingDeclare(US_ASCII);
extern OnigEncodingDeclare(UTF_16BE);
extern OnigEncodingDeclare(UTF_16LE);
extern OnigEncodingDeclare(UTF_32BE);
extern OnigEncodingDeclare(UTF_32LE);
extern OnigEncodingDeclare(EUC_JP);
extern OnigEncodingDeclare(Windows_31J);
extern OnigEncodingDeclare(BIG5);
extern OnigEncodingDeclare(BIG5_HKSCS);
extern OnigEncodingDeclare(BIG5_UAO);
extern OnigEncodingDeclare(CESU_8);
extern OnigEncodingDeclare(CP949);
extern OnigEncodingDeclare(Emacs_Mule);
extern OnigEncodingDeclare(EUC_KR);
extern OnigEncodingDeclare(EUC_TW);
extern OnigEncodingDeclare(GB18030);
extern OnigEncodingDeclare(GBK);
extern OnigEncodingDeclare(ISO_8859_1);
extern OnigEncodingDeclare(ISO_8859_2);
extern OnigEncodingDeclare(ISO_8859_3);
extern OnigEncodingDeclare(ISO_8859_4);
extern OnigEncodingDeclare(ISO_8859_5);
extern OnigEncodingDeclare(ISO_8859_6);
extern OnigEncodingDeclare(ISO_8859_7);
extern OnigEncodingDeclare(ISO_8859_8);
extern OnigEncodingDeclare(ISO_8859_9);
extern OnigEncodingDeclare(ISO_8859_10);
extern OnigEncodingDeclare(ISO_8859_11);
extern OnigEncodingDeclare(ISO_8859_13);
extern OnigEncodingDeclare(ISO_8859_14);
extern OnigEncodingDeclare(ISO_8859_15);
extern OnigEncodingDeclare(ISO_8859_16);
extern OnigEncodingDeclare(KOI8_R);
extern OnigEncodingDeclare(KOI8_U);
extern OnigEncodingDeclare(Shift_JIS);
extern OnigEncodingDeclare(Windows_1250);
extern OnigEncodingDeclare(Windows_1251);
extern OnigEncodingDeclare(Windows_1252);
extern OnigEncodingDeclare(Windows_1253);
extern OnigEncodingDeclare(Windows_1254);
extern OnigEncodingDeclare(Windows_1257);
static const OnigEncoding encodings[] = {
    &OnigEncodingName(ASCII), /* 0 ASCII-8BIT */
    &OnigEncodingName(UTF_8), /* 1 UTF-8 */
    &OnigEncodingName(US_ASCII), /* 2 US-ASCII */
    &OnigEncodingName(UTF_16BE), /* 3 UTF-16BE */
    &OnigEncodingName(UTF_16LE), /* 4 UTF-16LE */
    &OnigEncodingName(UTF_32BE), /* 5 UTF-32BE */
    &OnigEncodingName(UTF_32LE), /* 6 UTF-32LE */
    &OnigEncodingName(ASCII), /* 7 UTF-16 */
    &OnigEncodingName(ASCII), /* 8 UTF-32 */
    &OnigEncodingName(UTF_8), /* 9 UTF8-MAC */
    &OnigEncodingName(EUC_JP), /* 10 EUC-JP */
    &OnigEncodingName(Windows_31J), /* 11 Windows-31J */
    &OnigEncodingName(BIG5), /* 12 Big5 */
    &OnigEncodingName(BIG5_HKSCS), /* 13 Big5-HKSCS */
    &OnigEncodingName(BIG5_UAO), /* 14 Big5-UAO */
    &OnigEncodingName(CESU_8), /* 15 CESU-8 */
    &OnigEncodingName(CP949), /* 16 CP949 */
    &OnigEncodingName(Emacs_Mule), /* 17 Emacs-Mule */
    &OnigEncodingName(EUC_KR), /* 18 EUC-KR */
    &OnigEncodingName(EUC_TW), /* 19 EUC-TW */
    &OnigEncodingName(GB18030), /* 20 GB18030 */
    &OnigEncodingName(GBK), /* 21 GBK */
    &OnigEncodingName(ISO_8859_1), /* 22 ISO-8859-1 */
    &OnigEncodingName(ISO_8859_2), /* 23 ISO-8859-2 */
    &OnigEncodingName(ISO_8859_3), /* 24 ISO-8859-3 */
    &OnigEncodingName(ISO_8859_4), /* 25 ISO-8859-4 */
    &OnigEncodingName(ISO_8859_5), /* 26 ISO-8859-5 */
    &OnigEncodingName(ISO_8859_6), /* 27 ISO-8859-6 */
    &OnigEncodingName(ISO_8859_7), /* 28 ISO-8859-7 */
    &OnigEncodingName(ISO_8859_8), /* 29 ISO-8859-8 */
    &OnigEncodingName(ISO_8859_9), /* 30 ISO-8859-9 */
    &OnigEncodingName(ISO_8859_10), /* 31 ISO-8859-10 */
    &OnigEncodingName(ISO_8859_11), /* 32 ISO-8859-11 */
    &OnigEncodingName(ISO_8859_13), /* 33 ISO-8859-13 */
    &OnigEncodingName(ISO_8859_14), /* 34 ISO-8859-14 */
    &OnigEncodingName(ISO_8859_15), /* 35 ISO-8859-15 */
    &OnigEncodingName(ISO_8859_16), /* 36 ISO-8859-16 */
    &OnigEncodingName(KOI8_R), /* 37 KOI8-R */
    &OnigEncodingName(KOI8_U), /* 38 KOI8-U */
    &OnigEncodingName(Shift_JIS), /* 39 Shift_JIS */
    &OnigEncodingName(Windows_1250), /* 40 Windows-1250 */
    &OnigEncodingName(Windows_1251), /* 41 Windows-1251 */
    &OnigEncodingName(Windows_1252), /* 42 Windows-1252 */
    &OnigEncodingName(Windows_1253), /* 43 Windows-1253 */
    &OnigEncodingName(Windows_1254), /* 44 Windows-1254 */
    &OnigEncodingName(Windows_1257), /* 45 Windows-1257 */
    &OnigEncodingName(ASCII), /* 46 IBM437 */
    &OnigEncodingName(ASCII), /* 47 IBM720 */
    &OnigEncodingName(ASCII), /* 48 IBM737 */
    &OnigEncodingName(ASCII), /* 49 IBM775 */
    &OnigEncodingName(ASCII), /* 50 CP850 */
    &OnigEncodingName(ASCII), /* 51 IBM852 */
    &OnigEncodingName(ASCII), /* 52 CP852 */
    &OnigEncodingName(ASCII), /* 53 IBM855 */
    &OnigEncodingName(ASCII), /* 54 CP855 */
    &OnigEncodingName(ASCII), /* 55 IBM857 */
    &OnigEncodingName(ASCII), /* 56 IBM860 */
    &OnigEncodingName(ASCII), /* 57 IBM861 */
    &OnigEncodingName(ASCII), /* 58 IBM862 */
    &OnigEncodingName(ASCII), /* 59 IBM863 */
    &OnigEncodingName(ASCII), /* 60 IBM864 */
    &OnigEncodingName(ASCII), /* 61 IBM865 */
    &OnigEncodingName(ASCII), /* 62 IBM866 */
    &OnigEncodingName(ASCII), /* 63 IBM869 */
    &OnigEncodingName(ASCII), /* 64 Windows-1258 */
    &OnigEncodingName(ASCII), /* 65 GB1988 */
    &OnigEncodingName(ASCII), /* 66 macCentEuro */
    &OnigEncodingName(ASCII), /* 67 macCroatian */
    &OnigEncodingName(ASCII), /* 68 macCyrillic */
    &OnigEncodingName(ASCII), /* 69 macGreek */
    &OnigEncodingName(ASCII), /* 70 macIceland */
    &OnigEncodingName(ASCII), /* 71 macRoman */
    &OnigEncodingName(ASCII), /* 72 macRomania */
    &OnigEncodingName(ASCII), /* 73 macThai */
    &OnigEncodingName(ASCII), /* 74 macTurkish */
    &OnigEncodingName(ASCII), /* 75 macUkraine */
    &OnigEncodingName(BIG5), /* 76 CP950 */
    &OnigEncodingName(BIG5_HKSCS), /* 77 CP951 */
    &OnigEncodingName(ASCII), /* 78 IBM037 */
    &OnigEncodingName(Emacs_Mule), /* 79 stateless-ISO-2022-JP */
    &OnigEncodingName(EUC_JP), /* 80 eucJP-ms */
    &OnigEncodingName(EUC_JP), /* 81 CP51932 */
    &OnigEncodingName(EUC_JP), /* 82 EUC-JIS-2004 */
    &OnigEncodingName(EUC_KR), /* 83 GB2312 */
    &OnigEncodingName(EUC_KR), /* 84 GB12345 */
    &OnigEncodingName(ASCII), /* 85 ISO-2022-JP */
    &OnigEncodingName(ASCII), /* 86 ISO-2022-JP-2 */
    &OnigEncodingName(ASCII), /* 87 CP50220 */
    &OnigEncodingName(ASCII), /* 88 CP50221 */
    &OnigEncodingName(ISO_8859_6), /* 89 Windows-1256 */
    &OnigEncodingName(ISO_8859_8), /* 90 Windows-1255 */
    &OnigEncodingName(ISO_8859_11), /* 91 TIS-620 */
    &OnigEncodingName(ISO_8859_11), /* 92 Windows-874 */
    &OnigEncodingName(Shift_JIS), /* 93 MacJapanese */
    &OnigEncodingName(ASCII), /* 94 UTF-7 */
    &OnigEncodingName(UTF_8), /* 95 UTF8-DoCoMo */
    &OnigEncodingName(Windows_31J), /* 96 SJIS-DoCoMo */
    &OnigEncodingName(UTF_8), /* 97 UTF8-KDDI */
    &OnigEncodingName(Windows_31J), /* 98 SJIS-KDDI */
    &OnigEncodingName(ASCII), /* 99 ISO-2022-JP-KDDI */
    &OnigEncodingName(Emacs_Mule), /* 100 stateless-ISO-2022-JP-KDDI */
    &OnigEncodingName(UTF_8), /* 101 UTF8-SoftBank */
    &OnigEncodingName(Windows_31J), /* 102 SJIS-SoftBank */
};
