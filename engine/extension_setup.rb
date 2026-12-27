# frozen_string_literal: true

# Loaded before an extconf.rb: see extensions.rb.
require "rbconfig"
require "mkmf"

library = ENV.fetch("BOR_CAPI")
include_dir = ENV.fetch("BOR_INCLUDE")
[RbConfig::CONFIG, RbConfig::MAKEFILE_CONFIG].each do |config|
  config["rubyhdrdir"] = include_dir
  config["LIBRUBYARG"] = config["LIBRUBYARG_SHARED"] = config["LIBRUBYARG_STATIC"] = library
  config["LIBRUBY"] = config["LIBRUBY_A"] = config["LIBRUBY_SO"] = ""
end
$hdrdir = include_dir
$top_srcdir = include_dir
$LIBRUBYARG = $LIBRUBYARG_STATIC = $LIBRUBYARG_SHARED = library
# What a test program links with is found when it runs too.
$LDFLAGS = "#{$LDFLAGS} -Wl,-rpath,#{File.dirname(library)}"
