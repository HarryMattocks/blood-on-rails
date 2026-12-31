module Bor
  # What a page reads of the app's own files: the assets by their name (their digest and what is in them), the
  # packages of the import map, and the setting of where assets are served from. Which there are is asked when the server starts;
  # what is in a file is read when a page wants it, as Propshaft does.
  module Assets
    NIL = V.new(".None", :nil).freeze
    PACKAGE = %w[name path integrity].freeze

    def static?(v) = %i[assembly load_path page_config].include?(v.type) || super
    def blood(t) = t == :bytes ? "rt.S" : super
    def unitable?(t) = %i[asset map_package].include?(t) || super
    def show(t) = { asset: "an asset", bytes: "what is in a file", map_package: "a package of the import map", page_config: "the page's settings", assembly: "the assets", load_path: "the assets" }[t] || super

    def rails_app_call(me, n, args, used)
      return V.new(nil, :assembly) if n.name == :assets && args.empty? && defined?(Propshaft::Assembly) && Rails.application.assets.instance_of?(Propshaft::Assembly)
      super
    end
    def assembly_call(_me, n, args, _used) = n.name == :load_path && args.empty? ? V.new(nil, :load_path) : nil
    def fact_list(what, name) = facts.value(["assets_#{what}"], name) || nope("#{name}: not a list of texts")
    def load_path_call(_me, n, args, _used)
      return nil unless n.name == :find && args.size == 1 && !n.block
      s = settle(expr(args[0]))
      return s if s.type == :never
      nope("an asset found by #{show(s.type)}", n) unless %i[str safe].include?(s.type)
      hold("cx.facts.place(cx.rt, #{fact_list("names", "the names of the assets")}, #{s.code})", [:opt, :asset])
    end
    def asset_call(me, n, args, _used)
      return nil unless args.empty?
      case n.name
      when :digest then hold("cx.facts.nth(#{fact_list("digests", "the digests of the assets")}, #{me.code})", :str)
      when :content then hold("cx.rt.file_text(cx.facts.nth(#{fact_list("files", "the files of the assets")}, #{me.code}))?", :bytes)
      end
    end

    # What is in a file, as bytes: it may be looked through for what is plain ASCII, and that is all that is done with it here.
    def bytes_call(me, n, args, used)
      return me if %i[to_s itself freeze].include?(n.name) && args.empty? && n.block.nil?
      nope("`#{n.name}` on what is in a file", n) unless n.name == :scan && n.block.nil?
      found = held(settle(typed_call(V.new(me.code, :str), n, args, used)))
      only_ascii(found, n)
      found
    end
    def only_ascii(v, n)
      if arr?(v.type) then walk(v) { |x| only_ascii(held(x), n) }
      elsif opt?(v.type) then some(v) { |x| only_ascii(x, n) }
      elsif %i[str safe].include?(v.type) then emit "cx.rt.plain_out_of_a_file(#{v.code})?"
      elsif v.type != :nil then nope("#{show(v.type)} out of a file", n) end
    end

    # Rails.application.importmap.preloaded_module_packages(resolver: self): { address => package }. The import map
    # works it out once for each cache_key and keeps it. importmap-rails 2.2 also takes the page's entry_point (the
    # packages preloaded for it) and a cache_key; where every pin's preload is true or false, neither changes the answer.
    def importmap_call(me, n, args, used)
      return super unless n.name == :preloaded_module_packages
      o = args.size == 1 && args[0].is_a?(Prism::KeywordHashNode) ? args[0].elements : []
      nope("preloaded_module_packages with #{o.size} things given", n) unless o.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) }
      given = o.to_h { [_1.key.unescaped.to_sym, _1.value] }
      r = given[:resolver]
      nope("preloaded_module_packages with #{(given.keys - %i[resolver entry_point cache_key]).join(", ")}", n) if (given.keys - %i[resolver entry_point cache_key]).any?
      # The page itself, or its helpers: an address of an asset is the same for all of them while the host is a setting.
      nope("preloaded_module_packages without the page or its helpers as its resolver", n) unless r.is_a?(Prism::SelfNode) && view? || (r && expr(r).type.then { _1.is_a?(Array) && _1[0] == :helpers })
      entry = given[:entry_point] && settle(expr(given[:entry_point]))
      key = given[:cache_key] && settle(expr(given[:cache_key]))
      if entry || key
        facts.same(["packages", "plain"], "whether the import map preloads for every entry point alike")
        # Pins that preload for some entry points only: the packages kept are those of "application", under its own key.
        unless Facts::Asks.packages(@app, "plain")
          [[entry, %w[application]], [key, %w[application preloaded_module_packages]]].each do |v, ok|
            next if v.nil? || ok.include?(v.lit.to_s)
            nope("preloaded_module_packages given #{show(v.type)}, where pins preload for some entry points only", n) unless %i[str sym].include?(v.type) && v.lit.nil?
            emit "if !(#{ok.map { "cx.rt.same(#{v.code}, #{text(_1)})" }.join(" || ")}) { fail cx.rt.elsewhere(\"the packages of another entry point of the import map\") }"
          end
        end
      end
      asset_host(n)
      i = packages("addresses")
      h = hash_new(:str, :map_package)
      k = tmp
      emit "for #{k} in 0..cx.facts.size(#{i}) { #{hkeys(h)}.push(cx.facts.nth(#{i}, #{k}.to_u32()))"
      emit "#{hvals(h)}.push(#{k}.to_u32()) }"
      h
    end
    def packages(what) = facts.value(["packages", what], "the packages of the import map") || nope("the import map")
    def map_package_call(me, n, args, _used)
      return nil unless args.empty?
      if PACKAGE.include?(n.name.to_s)
        v = hold("cx.facts.nth(#{packages(n.name.to_s)}, #{me.code})", :str)
        return v unless n.name == :integrity
        return hold("(if #{v.code}.len() == 0 { Option<rt.S>.None } else { Option.Some(#{v.code}) })", [:opt, :str])
      end
      V.new("(cx.facts.nth(#{packages("preload")}, #{me.code}).len() > 0)", :bool) if n.name == :preload
    end

    # `config` in a page is its controller's.
    def free_call(n, args, used)
      return V.new(nil, :page_config) if n.name == :config && n.receiver.nil? && args.empty? && n.block.nil? && view? && !@fn.vars.key?(:config) && !@app.find_def(Object.const_get(@fn.raw_cls)._helpers, :config)
      super
    end
    def page_config_call(_me, n, args, _used) = n.name == :asset_host && args.empty? ? asset_host(n) : nil
    # `of` names the controller whose helpers resolve the addresses, where it is not the page's own (a method of a
    # module that is given ApplicationController.helpers has no page of its own).
    def asset_host(n, of = nil)
      note(:asset_host) if @fn.raw_cls && !of
      # Middleware stands before any controller: there it is what every controller starts from.
      c = of ? Object.const_get(of) : @fn.raw_cls ? Object.const_get(@fn.raw_cls) : ActionController::Base
      nope("asset_host of #{c}", n) unless c.respond_to?(:config)
      h = c.config.asset_host
      nope("an asset_host that is worked out for each asset", n) unless h.nil? || h.is_a?(String)
      c = Object.const_get(@fn.cls) if h != ActionController::Base.config.asset_host && of.nil? && @fn.cls
      c = ActionController::Base if h == ActionController::Base.config.asset_host
      fact(["asset_host", c.name], "where assets are served from", n)
    end

    # ---------- kept by the process ----------

    def cacheable?(t) = t == :map_package || super
    def to_cached(v, n) = v.type == :map_package ? "cx.rt.mv_int(#{settle(v).code}.to_i64())" : super
    def cached_kinds(t) = t == :map_package ? [3] : super
    def from_cached(x, t, n)
      return super unless t == :map_package
      v = super(x, :int, n)
      V.new("#{v.code}.to_u32()", :map_package)
    end
  end
  module Facts::Asks
    module_function
    def assets_all = Rails.application.assets.load_path.assets.sort_by { _1.logical_path.to_s.b }
    def assets_names(_app) = assets_all.map { _1.logical_path.to_s }
    def assets_files(_app) = assets_all.map { _1.path.to_s }
    def assets_digests(_app) = assets_all.map(&:digest)
    def packages(_app, what)
      map = Rails.application.importmap
      return map.send(:expanded_packages_and_directories).values.all? { [true, false].include?(_1.preload) } if what == "plain"
      all = map.preloaded_module_packages(resolver: ApplicationController.helpers)
      return all.keys.map(&:to_s) if what == "addresses"
      all.values.map { |p| what == "preload" ? (p.preload ? "yes" : "") : p.public_send(what).to_s }
    end
    def asset_host(_app, c) = Object.const_get(c).config.asset_host
  end
  class Compiler
    prepend Assets
  end
end
