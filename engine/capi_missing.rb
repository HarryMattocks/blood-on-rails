# frozen_string_literal: true

# Writes c/capi_missing.c: every function that the headers declare and the C API library does not have, each raising
# NotImplementedError with its name. Without one, calling it would end the process. Usage: capi_missing.rb OUT_DIR,
# after capi_build.sh.
Dir.chdir(__dir__)
objects = Dir[File.join(ARGV[0], "capi/*.o")].reject { |f| f.end_with?("capi_missing.o") }
defined = `nm -g --defined-only #{objects.join(" ")}`.scan(/ [A-Za-z] (\w+)$/).flatten.uniq
# What is a function in the headers, and not one of their own inline ones.
source = "#include <ruby.h>\n" + (Dir["include/ruby/*.h"] - %w[include/ruby/ruby.h include/ruby/vm.h include/ruby/win32.h]).sort.map { |f| "#include <#{f.delete_prefix("include/")}>\n" }.join
arch = ENV["BOR_ARCHHDR"] || File.expand_path("~/.local/share/mise/installs/ruby/3.3.14/include/ruby-3.3.0/x86_64-linux")
text = IO.popen(["gcc", "-E", "-P", "-w", "-DRUBY_EXPORT", "-Iinclude", "-I#{arch}", "-x", "c", "-"], "r+") { |io| io << source; io.close_write; io.read }
declared = text.scan(/\b((?:rb|ruby|st|onig|onigenc)_\w+)\s*\((?!\*)[^;{}]*\)\s*(?:__attribute__\s*\(\(.*?\)\)\s*)*;/m).flatten.uniq
inline = text.scan(/static (?:__inline__|inline)[^;{]*?\b((?:rb|ruby|st|onig|onigenc|rbimpl)_\w+)\s*\([^;{]*\)\s*\{/m).flatten
types = text.scan(/typedef[^;]*?\b(\w+)\s*\([^;]*;/m).flatten + text.scan(/typedef[^;]*?\(\s*\*?\s*(\w+)\s*\)[^;]*;/m).flatten
missing = (declared - defined - inline - types).sort
File.write "c/capi_missing.c", <<~C
  /* Written by capi_missing.rb. Do not edit. What the C API library does not have yet: #{missing.size} functions. */
  __attribute__((noreturn)) void bor_missing(const char *name);
  #define MISSING(name) __attribute__((weak)) void name(void) { bor_missing(#name); }
  #{missing.map { |n| "MISSING(#{n})" }.join("\n")}
C
puts "#{missing.size} missing of #{(declared - inline - types).size}"
