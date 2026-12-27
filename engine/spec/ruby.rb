# Lets CRuby run ruby/spec files with the small mspec.
RUBY_EXE = ENV.fetch("BOR_RUBY")
require_relative "mspec"
$LOADED_FEATURES << File.join(ENV.fetch("BOR_SPECS"), "spec_helper.rb")
