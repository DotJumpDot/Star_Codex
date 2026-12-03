/// Chaply novel cipher — offline recovery of the site's PUA→Thai table.
///
/// Chaply serves novel body text with Thai letters replaced by
/// Private-Use-Area codepoints (U+E000…) and renders them through its
/// modified font `Prompt-Regular-CHAPLY.ttf`
/// (`https://www.chaply.net/fonts/Prompt/Prompt-Regular-CHAPLY.ttf`).
/// The table below was recovered on 2026-12-03 by comparing each PUA
/// glyph outline in that TTF against the same font's own Thai glyphs
/// (exact-outline match, 53 of the font's 151 PUA cmap entries).
///
/// Coverage: every PUA codepoint used by the verified free novel chapters
/// (40 unique codepoints across two books, 0 unmapped) is in this table.
/// The remaining entries are unused stylistic variants — an unmapped
/// codepoint is passed through unchanged (never crashes, never invents
/// text). Combining marks (ี ่ ้ …) and ASCII already arrive as-is.
library;

/// PUA codepoint → the Thai codepoint with the same glyph outline.
const Map<int, int> chaplyPuaMap = {
  0xE000: 0x0E01, // ก
  0xE001: 0x0E02, // ข
  0xE002: 0x0E03, // ฃ
  0xE003: 0x0E04, // ค
  0xE004: 0x0E05, // ฅ
  0xE005: 0x0E06, // ฆ
  0xE006: 0x0E07, // ง
  0xE007: 0x0E08, // จ
  0xE008: 0x0E09, // ฉ
  0xE009: 0x0E0A, // ช
  0xE00A: 0x0E0B, // ซ
  0xE00B: 0x0E0C, // ฌ
  0xE00C: 0x0E0D, // ญ
  0xE00D: 0x0E14, // ด
  0xE00E: 0x0E15, // ต
  0xE00F: 0x0E16, // ถ
  0xE010: 0x0E17, // ท
  0xE011: 0x0E18, // ธ
  0xE012: 0x0E19, // น
  0xE013: 0x0E1A, // บ
  0xE014: 0x0E1B, // ป
  0xE015: 0x0E1C, // ผ
  0xE016: 0x0E1D, // ฝ
  0xE017: 0x0E1E, // พ
  0xE018: 0x0E1F, // ฟ
  0xE019: 0x0E20, // ภ
  0xE01A: 0x0E21, // ม
  0xE01B: 0x0E22, // ย
  0xE01C: 0x0E23, // ร
  0xE01D: 0x0E25, // ล
  0xE01E: 0x0E27, // ว
  0xE01F: 0x0E28, // ศ
  0xE020: 0x0E29, // ษ
  0xE021: 0x0E2A, // ส
  0xE022: 0x0E2B, // ห
  0xE023: 0x0E2C, // ฬ
  0xE024: 0x0E2D, // อ
  0xE025: 0x0E2E, // ฮ
  0xE026: 0x0E30, // ะ
  0xE027: 0x0E32, // า
  0xE028: 0x0E34, // ิ
  0xE029: 0x0E35, // ี
  0xE02A: 0x0E36, // ึ
  0xE02B: 0x0E37, // ื
  0xE02C: 0x0E38, // ุ
  0xE02D: 0x0E39, // ู
  0xE02E: 0x0E40, // เ
  0xE02F: 0x0E41, // แ
  0xE030: 0x0E42, // โ
  0xE031: 0x0E43, // ใ
  0xE032: 0x0E44, // ไ
  0xE033: 0x0E33, // ำ
  0xE034: 0x0E31, // ั
};

/// Replaces every mapped PUA codepoint with its Thai counterpart. An
/// unmapped codepoint (PUA variant, emoji, anything else) is left as-is.
String chaplyDecode(String text) {
  if (!text.codeUnits.any(chaplyPuaMap.containsKey)) return text;
  final out = StringBuffer();
  for (final rune in text.runes) {
    out.writeCharCode(chaplyPuaMap[rune] ?? rune);
  }
  return out.toString();
}
