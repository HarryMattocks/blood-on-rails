# Writes src/normal_tables.blood, what String#unicode_normalize looks characters up in, from the tables of the Ruby
# that runs this. Every number takes three characters of six bits each, counted from "0".
require "rbconfig"
require "unicode_normalize/tables"
include UnicodeNormalize

def three(n) = [12, 6, 0].map { |k| (48 + (n >> k & 63)).chr }.join
def text(s) = '"' + s.gsub("\\") { "\\\\" } + '"'

# Records of a character and where its replacement starts, sorted, with one more at the end.
def table(name, from)
  to = +""
  keys = from.sort_by { |k, _| k.ord }.map { |k, v| [three(k.ord) + three(to.size / 3), v.codepoints.each { |c| to << three(c) }][0] }
  "const #{name}: str = #{text(keys.join + three(0x3FFFF) + three(to.size / 3))}\nconst #{name}_TO: str = #{text(to)}\n"
end

classes = CLASS_TABLE.map { |k, v| [k.ord, v] }.sort.slice_when { |a, b| b != [a[0] + 1, a[1]] }.map { |r| [r[0][0], r[-1][0], r[0][1]] }
accent = Regexp.new("\\A#{ACCENTS}\\z")
accents = [*0..0xD7FF, *0xE000..0x10FFFF].select { |c| [c].pack("U").match?(accent) }.slice_when { |a, b| b != a + 1 }.map { |r| [r[0], r[-1]] }
pairs = COMPOSITION_TABLE.map { |k, v| [*k.codepoints, v.ord] }.sort
File.write File.expand_path("../../src/normal_tables.blood", __dir__), <<~BLOOD
  /// Unicode #{RbConfig::CONFIG["UNICODE_VERSION"]}'s tables for src/normal.blood, written by vendor/ruby/normal.rb. Do not edit.
  namespace rb

  /// First and last character of a run, and its combining class.
  const CLASSES: str = #{text(classes.flatten.map { |n| three(n) }.join)}
  /// First and last character of a run of those Ruby keeps with the letter before them.
  const ACCENTS: str = #{text(accents.flatten.map { |n| three(n) }.join)}
  /// Two characters and the one they make.
  const PAIRS: str = #{text(pairs.flatten.map { |n| three(n) }.join)}
  #{table("CANONICAL", DECOMPOSITION_TABLE)}#{table("COMPATIBLE", KOMPATIBLE_TABLE)}
BLOOD
