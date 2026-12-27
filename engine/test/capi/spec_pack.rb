# Packs one of ruby-spec's optional/capi files as spec/pack.rb does, with our helper in place of its own.
require_relative "../../pack" unless defined?(Pack)

root = ENV.fetch("BOR_SPECS")
capi = "#{root}/optional/capi"
own = Pack.instance_method(:compile)
Pack.define_method(:compile) do |path, **how|
  path == "#{capi}/spec_helper.rb" ? own.bind_call(self, File.expand_path("spec_helper.rb", __dir__), as: path) : own.bind_call(self, path, **how)
end
load File.expand_path("../../spec/pack.rb", __dir__)
