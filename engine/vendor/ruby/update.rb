# frozen_string_literal: true

# Brings the encoding code of a Ruby source tree here: update.rb RUBY_SOURCE. Run it with the Ruby it belongs to, whose
# list of encodings is written out too. The converters' tables are packed into trans/tables.bin.
require "fileutils"
require "tmpdir"

src = File.expand_path(ARGV.fetch(0))
here = __dir__
engine = File.expand_path("../..", here)

plain = %w[regcomp.c regenc.c regenc.h regerror.c regexec.c regint.h regparse.c regparse.h regsyntax.c st.c encindex.h transcode_data.h include/ruby/onigmo.h include/ruby/st.h enc/unicode.c enc/unicode/15.0.0/casefold.h enc/unicode/15.0.0/name2ctype.h]
plain += Dir.children("#{src}/enc").grep(/\.[ch]\z/).reject { |f| f =~ /encdb|encinit|mktable|unicode|gb2312/ }.map { |f| "enc/#{f}" }
plain.sort.uniq.each do |f|
  FileUtils.mkdir_p File.dirname("#{here}/#{f}")
  FileUtils.cp "#{src}/#{f}", "#{here}/#{f}"
end
FileUtils.mkdir_p "#{here}/enc/jis"
FileUtils.cp "#{src}/enc/jis/props.h.blt", "#{here}/enc/jis/props.h"

# transcode.c without the half that deals in Ruby objects.
lines = File.readlines("#{src}/transcode.c")
code = lines.join
part = lambda do |from, to|
  a = code.index(from) or abort "transcode.c has no #{from}"
  b = code.index(to, a) or abort "transcode.c has no #{to}"
  code[a...b]
end
body = +""
body << part["static unsigned char *\nallocate_converted_string(", "static int\nfree_inner_transcode_i("]
body << part["static transcoder_entry_t *\nmake_transcoder_entry(", "static void\ndeclare_transcoder("]
body << part["#define encoding_equal(", "int rb_require_internal_silent("]
body << "static const rb_transcoder *\nload_transcoder_entry(transcoder_entry_t *entry)\n{\n    return entry->transcoder;\n}\n\n"
body << part["static const char*\nget_replacement_character(", "static size_t\nrb_transcoding_memsize("]
body << part["static rb_econv_t *\nrb_econv_alloc(", "size_t\nrb_econv_memsize("]
body << part["int\nrb_econv_putbackable(", "/*\n * Append `len` bytes"]
body << part["static int\nrb_econv_add_converter(", "void\nrb_econv_binmode("]
body << part["static int\nmake_replacement(", "#if 1\n#define hash_fallback"]
File.write "#{here}/transcode.c", "/* The converter engine of Ruby's transcode.c, copied by update.rb without the parts that deal in Ruby objects. */\n\n#{body}"

# memory_view.c for the C API library, without the headers from inside Ruby.
File.write "#{here}/memory_view.c", File.read("#{src}/memory_view.c").gsub(%r{^#include "(internal|vm_sync)[^"]*"\n}, "")

# The converters, with their tables moved out into one binary file.
FileUtils.mkdir_p "#{here}/trans"
blob = "".b
names = Dir["#{src}/enc/trans/*.trans"].map { |f| File.basename(f, ".trans") }
names = names.sort_by { |e| e.scan(/(\d+)|(\D+)/).map { |n, a| a || [n.size, n.to_i] }.flatten }
Dir.mktmpdir do |tmp|
  names.each_slice(4) do |some|
    some.map { |n| spawn(RbConfig.ruby, "-W0", "tool/transcode-tblgen.rb", "-o", "#{tmp}/#{n}.c", "enc/trans/#{n}.trans", chdir: src, out: File::NULL) }.each { |pid| Process.wait pid; abort "tblgen failed" unless $?.success? }
  end
  names.each do |n|
    text = File.read("#{tmp}/#{n}.c")
    defines = text.scan(/^#define (\w+) WORDINDEX2INFO\((\d+)\)/).to_h
    File.write "#{tmp}/dump.c", <<~C
      #include "#{engine}/c/ruby_shim.h"
      #include "#{tmp}/#{n}.c"
      void rb_register_transcoder(const rb_transcoder *t) {}
      int main(void) { fwrite(#{n}_byte_array, 1, sizeof #{n}_byte_array, stdout); return fwrite(#{n}_word_array, 1, sizeof #{n}_word_array, stdout) == 0; }
    C
    system("cc", "-w", "-O0", "-I#{engine}/c/include", "-I#{here}/include", "-I#{here}", "-o", "#{tmp}/dump", "#{tmp}/dump.c") or abort "cannot compile #{n}"
    data = IO.popen(["#{tmp}/dump"], "rb", &:read)
    text.sub!(/^static const unsigned char\n\w+_byte_array\[(\d+)\] = \{.*?^\};\n/m, "") or abort n
    bytes = $1.to_i
    text.sub!(/^static const unsigned int\n\w+_word_array\[(\d+)\] = \{.*?^\};\n/m, "") or abort n
    words = $1.to_i
    data.bytesize == bytes + words * 4 or abort "#{n}: wrong size"
    blob << data.byteslice(bytes..)
    at = blob.bytesize - words * 4
    text.sub!(/^#define TRANSCODE_TABLE_INFO .*$/) { "#undef TRANSCODE_TABLE_INFO\n#define TRANSCODE_TABLE_INFO trans_tables + #{blob.bytesize}, #{bytes}, (const unsigned int *)(trans_tables + #{at}), #{words}, ((int)sizeof(unsigned int))" } or abort n
    if text =~ /\b\w+_byte_array\b/
      text.sub!(/^#undef TRANSCODE_TABLE_INFO/) { "#define #{n}_byte_array (trans_tables + #{blob.bytesize})\n#define #{n}_word_array ((const unsigned int *)(trans_tables + #{at}))\n#undef TRANSCODE_TABLE_INFO" }
    end
    blob << data.byteslice(0, bytes)
    blob << "\0" while blob.bytesize % 16 != 0
    text.gsub!(/"[^"\n]*"|\b[A-Za-z]\w+\b/) { |w| defines.key?(w) ? "WORDINDEX2INFO(#{defines[w]})" : w }
    File.write "#{here}/trans/#{n}.c", text.gsub(/\n{3,}/, "\n\n")
  end
end
File.binwrite "#{here}/trans/tables.bin", blob

# Ruby loads the newline converters first and the others in order of name.
order = ["newline"] + (names - ["newline"])
File.write "#{here}/trans/all.h", order.map { |n| "#include \"#{n}.c\"\n" }.join + "\nstatic void init_transcoders(void)\n{\n" + order.map { |n| "    Init_#{n}();\n" }.join + "}\n"

# Which code serves which encoding, by its place in Encoding.list.
sources = Dir["#{src}/enc/*.{c,h}"].reject { |f| f =~ /encdb|regenc/ }.map { |f| File.read(f) }
own = sources.flat_map { |t| t.scan(/^OnigEncodingDefine\(\w+, (\w+)\) = \{.*?"([^"]+)"/m) }.to_h { |sym, name| [name.downcase, sym] }
like = sources.flat_map { |t| t.scan(/^ENC_REPLICATE\("([^"]+)", "([^"]+)"\)/) }.to_h { |a, b| [a.downcase, b.downcase] }
code_of = lambda do |e|
  next "ASCII" if e.dummy?

  n = e.name.downcase
  n = like[n] until own[n] || !like[n]
  own[n] or abort "no code for #{e}"
end
list = Encoding.list
used = list.map(&code_of)
File.write "#{engine}/c/encodings.h", <<~C
  /* Written by vendor/ruby/update.rb. Do not edit. */
  #{used.uniq.map { |s| "extern OnigEncodingDeclare(#{s});" }.join("\n")}
  static const OnigEncoding encodings[] = {
  #{used.each_with_index.map { |s, i| "    &OnigEncodingName(#{s}), /* #{i} #{list[i].name} */" }.join("\n")}
  };
C
flags = list.map do |e|
  min = e.name =~ /\AUTF-(16|32)[BL]E/ ? $1.to_i / 8 : 1
  unicode = e.name =~ /\A(UTF(-?8|-16|-32)|CESU)/ && !e.dummy?
  single = min == 1 && (0..255).all? { |b| "#{b.chr}a".b.force_encoding(e).length == 2 && b.chr.force_encoding(e).valid_encoding? == ((b < 128) || e != Encoding::US_ASCII) }
  [e.name, min, e.dummy?, e.ascii_compatible?, single, !!unicode]
end
aliases = Encoding.aliases.reject { |k, _| %w[locale external filesystem internal].include?(k) }
File.write "#{engine}/src/enc_tables.blood", <<~B
  // Written by vendor/ruby/update.rb. Do not edit.
  namespace rb

  /// Every encoding by `Str.enc`, which is its place in Ruby's `Encoding.list`: name, fewest bytes in a character, and
  /// whether it is a dummy, holds ASCII as it is, has only characters of one byte, and is a form of Unicode.
  pub const ENCS: [(str, u64, bool, bool, bool, bool); #{flags.size}] = [
  #{flags.map { |f| "    (#{f.map(&:inspect).join(', ')})," }.join("\n")}
  ]

  pub const ENC_ALIASES: [(str, u8); #{aliases.size}] = [
  #{aliases.map { |a, n| "    (#{a.inspect}, #{list.index(Encoding.find(n))})," }.join("\n")}
  ]
B
