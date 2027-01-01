module Bor
  # `direct :name do |options| ... end` (or `do |record, options|`) in the routes: name_path and name_url run the block
  # on the page (instance_exec, with what is given and then the options given and the route's defaults), and give what it makes as a whole address, or as its path. Here
  # the block's `route_for(other, ...)` is other's own helper of the same kind: other_path where a path is asked
  # for (the address's path is what other_path gives), other_url where an address is. Anything else it gives is Rails'.
  # Those of Rails' own (rails_blob, rails_storage_proxy) are storage.rb's.
  module DirectRoutes
    def direct_helper(name)
      return nil unless defined?(ActionDispatch::Routing::RouteSet::CustomUrlHelper)
      (@direct_helpers ||= ObjectSpace.each_object(ActionDispatch::Routing::RouteSet::CustomUrlHelper).reject { |h| @app.framework?(h.block.source_location&.first.to_s) }.select { |h| Rails.application.routes.named_routes.path_helpers_module.method_defined?(:"#{h.name}_path") }.to_h { [_1.name.to_sym, _1] })[name]
    end
    def free_call(n, args, used)
      if n.receiver.nil? && (m = n.name.to_s.match(/\A(\w+)_(path|url)\z/)) && !@fn.vars.key?(n.name) && (h = direct_helper(m[1].to_sym))
        return direct_call(h, m[2] == "path", n, args)
      end
      if n.receiver.nil? && n.name == :route_for && !@direct_kind.nil? && args[0].is_a?(Prism::SymbolNode)
        return on_call_node(Hashes::Rewritten.new(n, args[1..], nil, :"#{args[0].unescaped}_#{@direct_kind}"))
      end
      super
    end
    def direct_call(h, only_path, n, args)
      nope("#{h.name} with a block", n) if n.block
      node, at = @app.lambda_node(h.block)
      ps = node.parameters&.parameters
      # Rails runs it as instance_exec(*args, defaults.merge(options)): what is given first, then the options (a hash
      # at the end of what is given). A block is loose about how many it is given: exactly as many it is here.
      nope("the direct route #{h.name} whose block takes #{ps ? "these" : "nothing"}", n) unless ps && ps.requireds.size >= 1 && ps.optionals.empty? && !ps.rest && ps.keywords.empty? && ps.requireds.all? { _1.respond_to?(:name) }
      vals, named = arguments(args)
      nope("#{h.name} given #{vals.size} where its block takes #{ps.requireds.size - 1} before the options", n) unless vals.size == ps.requireds.size - 1
      nope("#{h.name} given a hash worked out at the end", n) if vals.last && (vals.last.type == :options || hash?(real_type(vals.last)))
      defaults = h.defaults.to_h { |k, v| [k, from_ruby(v) || nope("the default #{k} of #{h.name}", n)] }
      options = V.new(nil, :options, defaults.merge(named))
      was, @direct_kind = @direct_kind, only_path ? "path" : "url"
      begin
        given = ps.requireds[0...-1].map(&:name).zip(vals.map { held(settle(_1)) }).to_h
        v = with_ctx({ file: at, mod: @fn.mod }) { scope(closed_over(h.block, node).merge(given).merge(ps.requireds[-1].name => options)) { settle(body(node.body)) } }
      ensure
        @direct_kind = was
      end
      nope("the direct route #{h.name}, which gives #{show(v.type)}", n) unless %i[str safe].include?(v.type)
      v
    end
  end
  class Compiler
    prepend DirectRoutes
  end
end
