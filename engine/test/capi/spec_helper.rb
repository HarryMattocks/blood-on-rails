# Stands in for ruby-spec's optional/capi/spec_helper.rb: the extensions are compiled already (spec.sh).
CAPI_SIZEOF_LONG = [0].pack("l!").size
def object_path = "#{ENV.fetch("BOR_CEXT")}/#{ENV["BOR_SIDE"] == "c" ? "c" : "e"}"
def compile_extension(name) = "#{object_path}/#{name}_spec.so"
def load_extension(name) = compile_extension(name).tap { |path| require path }
require "#{ENV.fetch("BOR_SPECS")}/spec_helper"
