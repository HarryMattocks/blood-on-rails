# frozen_string_literal: true

# Ripper from Ruby's own sources, with the parts of the parser it borrows from CRuby linked in and support.c for the rest.
# BOR_RUBY_SOURCE is an unpacked release of Ruby: Ripper's C is generated, and only releases have it.
require "mkmf"

source = ENV.fetch("BOR_RUBY_SOURCE")
abort "no ripper.c in #{source}: use a release of Ruby, not its repository" unless File.exist?("#{source}/ext/ripper/ripper.c")
# A release has no probes.h: Ruby's own build makes it, from this file when it is built without DTrace.
File.write("probes.h", File.read("#{source}/probes.dmyh")) unless File.exist?("#{source}/probes.h")

# Functions of CRuby that stand on their own, from one to the one before another.
piece = lambda do |file, from, to|
  lines = File.readlines("#{source}/#{file}")
  at = ->(name) { (lines.index { |line| line.start_with?("#{name}(") } or abort "#{file}: no #{name}") - 1 }
  text = lines[at[from]...at[to]].join
  # A comment, `enum` or macro about the next one may be cut in two.
  %(#line #{at[from] + 1} "#{file}"\n#{text[0..text.rindex(/^}/)]}\n)
end
File.write("pieces.c", <<~C)
  #include "internal.h"
  #include "internal/encoding.h"
  #include "internal/re.h"
  #include "internal/string.h"
  #include "internal/symbol.h"
  #include "ruby/encoding.h"
  #include "ruby/re.h"
  #include "ruby/util.h"
  #include "regint.h"
  #include "symbol.h"
  typedef char onig_errmsg_buffer[ONIG_MAX_ERROR_MESSAGE_LEN];
  #define is_identchar(p,e,enc) (ISALNUM((unsigned char)*(p)) || (*(p)) == '_' || !ISASCII(*(p)))
  #define errcpy(err, msg) strlcpy((err), (msg), ONIG_MAX_ERROR_MESSAGE_LEN)
  #define ARG_ENCODING_FIXED 16
  #define ARG_ENCODING_NONE 32
  #{piece["re.c", "char_to_option", "option_to_str"]}
  #{piece["re.c", "rb_char_to_option_kcode", "rb_reg_check"].sub("ENCINDEX_EUC_JP", 'rb_enc_find_index("EUC-JP")').sub("ENCINDEX_Windows_31J", 'rb_enc_find_index("Windows-31J")')}
  #{piece["symbol.c", "is_special_global_name", "rb_enc_symname2_p"]}
  #{piece["re.c", "read_escaped_byte", "rb_reg_preprocess_dregexp"].sub("return rb_reg_error_desc(str, 0, err)", "return bor_regexp_error(str, err)").sub("VALUE\nrb_reg_check_preprocess", "VALUE bor_regexp_error(VALUE, const char *);\n\\0")}
C

# Trees and the parser's memory are freed and marked with their parser, as support.c says.
text = File.read("#{source}/ext/ripper/ripper.c")
{ "    rb_gc_mark((VALUE)p->ast);\n" => "    bor_mark_parser(p, p->ast);\n", "    rb_gc_mark((VALUE)p->heap);\n" => "",
  "    if (p->tokenbuf) {\n        ruby_sized_xfree" => "    bor_drop_parser(p, p->ast);\n    if (p->tokenbuf) {\n        ruby_sized_xfree" }.each do |old, new|
  abort "ripper.c is not the one expected: #{old}" unless text.scan(old).size == 1
  text = text.sub(old) { new }
end
# The one id that ripper_init.c makes, and the message of $!.
text = text.gsub("STATIC_ID2SYM(id_assoc)", "(rb_id2sym)(id_assoc)").gsub("rb_attr_get(rb_errinfo(), idMesg)", "bor_message()")
text = text.sub("#include \"symbol.h\"\n") { "#{$&}#include \"#{__dir__}/ids.h\"\n" } or abort "ripper.c has no symbol.h"

# The names that have a number of their own.
known = File.read("#{source}/id.c").scan(/^    (?:\{(t\w+), ("[^"]+")\},|REGISTER_SYMID\((\w+), ("[^"]+")\);)/).map(&:compact)
File.write("ids.c", <<~C)
  #include "internal.h"
  #include "internal/symbol.h"
  #include "ruby/encoding.h"
  #{File.read("#{source}/id.c")[/^#define tDOT2.*?(?=^static|^#define op_tbl)/m]}
  #include "symbol.h"
  #define KNOWN(X) \\
  #{known.map { |id, name| "X(#{id}, #{name}) \\" }.join("\n  ")}

  #{File.read("#{__dir__}/ids_body.c")}
C

File.write("ripper_here.c", <<~C)
  #include "ruby/ruby.h"
  struct rb_ast_struct;
  void bor_mark_parser(void *parser, struct rb_ast_struct *ast);
  void bor_drop_parser(void *parser, struct rb_ast_struct *ast);
  #define rb_ast_dispose bor_ast_dispose
  #define rb_parser_malloc bor_parser_malloc
  #define rb_parser_free bor_parser_free
  #line 1 "ripper.c"
  #{text}
C

$VPATH << "#{source}/ext/ripper" << source
$INCFLAGS << " -I#{source}/ext/ripper -I#{source}"
$srcs = %w[ripper_here.c ripper_init.c eventids1.c eventids2.c parse.c node.c support.c pieces.c ids.c]
$objs = $srcs.map { |file| file.sub(/c\z/, "o") }
$defs << "-DRUBY_EXPORT"
# Its own functions before any of the same name elsewhere.
$DLDFLAGS << " -Wl,-Bsymbolic" unless RUBY_PLATFORM.include?("darwin")
create_makefile("ripper")
# Only these are Ripper; parse.c is CRuby's parser.
File.write("Makefile", "ripper_here.o ripper_init.o eventids1.o eventids2.o: DEFS += -DRIPPER -include $(srcdir)/nodes.h\n", mode: "a")
