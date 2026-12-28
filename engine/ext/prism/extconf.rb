# frozen_string_literal: true

# Prism, the parser that comes with Ruby, from the release's own source: CRuby has it built in.
require "mkmf"

source = ENV.fetch("BOR_RUBY_SOURCE")
$INCFLAGS = "-I#{source} #{$INCFLAGS}"
$VPATH << "#{source}/prism" << "#{source}/prism/util"
$srcs = Dir["#{source}/prism/*.c", "#{source}/prism/util/*.c"].sort
$objs = $srcs.map { |file| "#{File.basename(file, ".c")}.o" }
append_cflags("-DPRISM_EXPORT_SYMBOLS")
create_makefile("prism/prism")
