module Bor
  # `config` in a controller or its views (ActiveSupport::InheritableOptions, a class attribute): each setting read
  # from it (`config.relative_url_root`) is asked at the start on its own, not the whole of it, which holds all the
  # settings of Action Controller.
  module ControllerConfig
    def show(t) = t.is_a?(Array) && t[0] == :ctrl_config ? "the config of #{t[1]}" : super
    def class_attr(n, args)
      return super unless n.name == :config && args.empty? && n.receiver.nil? && %i[controller view].include?(@fn.kind)
      c = Object.const_get(@fn.raw_cls)
      return super unless c.respond_to?(:config) && c.config.instance_of?(ActiveSupport::InheritableOptions)
      note(:cattr, n.name) if @fn.kind == :controller
      V.new(nil, [:ctrl_config, c.name])
    end
    def ctrl_config_call(me, n, args, _used)
      nope("`#{n.name}` on the config of #{me.type[1]}", n) unless args.empty? && !n.block && n.name.match?(/\A[a-z_]\w*\z/)
      fact(["ctrl_config", me.type[1], n.name.to_s], "#{me.type[1]}.config.#{n.name}", n)
    end
  end
  module Facts::Asks
    module_function
    def ctrl_config(_app, c, name) = Object.const_get(c).config[name.to_sym]
  end
  class Compiler
    prepend ControllerConfig
  end
end
