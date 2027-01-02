module Bor
  # Whether a method's answer can only change when the app is started anew: it reads constants, the environment and the
  # app's configuration, and works on plain values. Anything not known to be so counts as not so.
  class Steady
    # Asked for when the app has started: its own additions count.
    def plain = @@plain ||= [String, Symbol, Integer, Float, Array, Hash, NilClass, TrueClass, FalseClass, Regexp, MatchData, Range, Enumerable, Comparable, Proc, URI::HTTP, URI::Generic, Set, Pathname, ActiveSupport::Duration, StandardError, *(defined?(Arel) ? [Arel::Attributes::Attribute, Arel::Nodes::Case, Arel::Nodes::Ordering] : [])].flat_map(&:instance_methods).to_h { [_1, true] }
    # The clock, chance, and ways round a name.
    NEVER = %i[sample shuffle shuffle! object_id hash send public_send __send__ method instance_variable_get instance_variable_set instance_eval instance_exec define_singleton_method singleton_method extend
               ago from_now since until before after to_time to_date to_datetime in_time_zone find_each load read write open realpath exist? file? directory? glob children entries mtime delete unlink mkpath rmtree
               read_attribute binread readlines each_line_of_file size? stat].to_h { [_1, true] }
    CHANGE = %i[<< push append prepend unshift insert concat pop shift clear replace store []= update delete_if keep_if merge!].to_h { [_1, true] }
    KERNEL = %i[Integer Float String Array Hash URI Rational Complex format sprintf lambda proc raise block_given? loop then tap freeze catch throw binding_of_nothing]
    TOOLS = { "URI" => %i[parse join split encode_www_form encode_www_form_component encode_uri_component decode_www_form_component], "JSON" => %i[parse generate dump], "YAML" => %i[load_file safe_load_file load safe_load], "Psych" => %i[load_file safe_load_file load safe_load], "Regexp" => %i[new escape union quote], "Set" => %i[new []],
              "Date" => %i[new civil], "Arel::Nodes::Case" => %i[new], "Arel::Nodes::Grouping" => %i[new], "Arel" => %i[sql star], "Hash" => %i[new []], "Array" => %i[new], "String" => %i[new], "Base64" => %i[encode64 strict_encode64 urlsafe_encode64 decode64 strict_decode64], 
              "I18n" => %i[t translate exists? locale default_locale available_locales], "ActionDispatch::Response" => %i[rack_status_code], "Rack::Utils" => %i[status_code escape parse_query build_query escape_html],
              "Digest::SHA256" => %i[hexdigest], "Digest::MD5" => %i[hexdigest], "ERB::Util" => %i[html_escape url_encode json_escape], "IPAddr" => %i[new] }
    attr_reader :outside

    # With `helpers` the methods are those of a view's helper modules, called on the view.
    def initialize(app, helpers: false) = (@app, @seen, @outside, @helpers = app, [], false, helpers)

    # nil when it is steady, else why not.
    def why(d, mod)
      return if @seen.include?(d.node)
      @seen << d.node
      return "it takes a block" if d.node.parameters&.block
      look(d.node.body, mod, d) || (d.node.parameters && look(d.node.parameters, mod, d))
    end

    def look(n, mod, d)
      case n
      when nil then return
      when Prism::ClassVariableReadNode, Prism::ClassVariableWriteNode, Prism::GlobalVariableReadNode, Prism::GlobalVariableWriteNode, Prism::XStringNode, Prism::InterpolatedXStringNode, Prism::SuperNode, Prism::ForwardingSuperNode, Prism::YieldNode,
           Prism::DefNode, Prism::ClassNode, Prism::ModuleNode, Prism::SingletonClassNode, Prism::ConstantWriteNode, Prism::InstanceVariableAndWriteNode, Prism::InstanceVariableOperatorWriteNode, Prism::InstanceVariableTargetNode
        return "`#{n.slice[0, 30]}`"
      when Prism::InstanceVariableReadNode, Prism::InstanceVariableWriteNode then return "`#{n.slice[0, 30]}` is state"
      when Prism::InstanceVariableOrWriteNode
        # A list or hash that starts empty is there to be filled while the page is made (`@sections ||= []`).
        return "#{n.name} is filled while the page is made" if ((n.value.is_a?(Prism::ArrayNode) || n.value.is_a?(Prism::HashNode)) && n.value.elements.empty?) || (n.value.is_a?(Prism::CallNode) && n.value.name == :new)
        # Kept once worked out. Set or cleared anywhere else, it is state.
        return "#{n.name} is state" if writes(d.file, n.name) != 1
        return for_good { look(n.value, mod, d) }
      when Prism::ConstantReadNode, Prism::ConstantPathNode
        return constant(n, mod)
      when Prism::CallNode
        return call(n, mod, d)
      when Prism::CallOrWriteNode, Prism::CallAndWriteNode, Prism::CallOperatorWriteNode, Prism::IndexOrWriteNode, Prism::IndexOperatorWriteNode, Prism::IndexAndWriteNode
        return "`#{n.slice[0, 30]}`"
      end
      n.compact_child_nodes.each { |c| r = look(c, mod, d) and return r }
      nil
    end

    # What a process keeps for good once it is worked out may read the app's own files: they are those of the deploy,
    # and working it out when the server starts is working it out a little earlier.
    def for_good
      was, @tree = @tree, true
      yield
    ensure
      @tree = was
    end
    TREE = %i[file glob read binread file? exist? directory? children hexdigest base64digest digest].to_h { [_1, true] }
    TREE_TOOLS = { "Dir" => %i[glob [] children], "File" => %i[join read binread file? exist? directory? basename dirname extname], "Digest::SHA256" => %i[new hexdigest file], "Digest::SHA1" => %i[new hexdigest file], "Digest::MD5" => %i[new hexdigest file] }

    LANGUAGE_WAYS = %i[to_sentence to_fs to_formatted_s human human_attribute_name localize].to_h { [_1, true] }
    def many_tongues? = defined?(I18n) && I18n.available_locales.size > 1 && @tongue_named.to_i.zero?

    def constant(n, mod)
      name = n.slice.delete_prefix("::")
      v = @app.const(name, mod)
      return "#{name}, which is not there" if v.nil?
      return if v.is_a?(Module)
      return "ENV as a value" if v.equal?(ENV)
      if @app.varies?(name.rpartition("::")[2], name.include?("::") ? @app.const(name.rpartition("::")[0], mod) : mod) then @outside = true end
      nil
    end

    def call(n, mod, d)
      rest = -> { [n.arguments, n.block].compact.each { |c| r = look(c, mod, d) and return r }; nil }
      # In an app with more than one language, what reads the page's language is not the same for every request.
      if many_tongues? && !n.receiver.nil? && LANGUAGE_WAYS[n.name] then return "`#{n.name}`, which is in the page's language" end
      # What a method puts into a hash of its own is its own affair.
      mine = n.name == :[]= && n.receiver.is_a?(Prism::LocalVariableReadNode)
      if @tree && TREE[n.name] then @outside = true end
      return "`#{n.name}`" if (NEVER[n.name] && !(@tree && TREE[n.name])) || n.name.end_with?("=") && !mine && !%i[== != === <= >=].include?(n.name)
      r = n.receiver
      if r.nil? || r.is_a?(Prism::SelfNode)
        return "@#{n.name}" if @helpers && n.name == :output_buffer
        # A translation by its full name, in the one language compiled pages have.
        if @helpers && %i[t translate l localize].include?(n.name) && many_tongues? then return "`#{n.name}`, which is in the page's language" end
        if @helpers && %i[t translate].include?(n.name) && (k = n.arguments&.arguments&.first).is_a?(Prism::StringNode) && !k.unescaped.start_with?(".") then return rest[] end
        return rest[] if KERNEL.include?(n.name) && (@helpers || (mod.method(n.name).owner == Kernel rescue false))
        if (o = @app.find_def(mod, n.name, singleton: !@helpers)) then return why(o, mod) || rest[] end
        return rest[] if n.name == :new && mod.is_a?(Class) && (mod < Data || mod < Struct) && !@app.find_def(mod, :initialize)
        return "`#{n.name}`" unless KERNEL.include?(n.name)
        return rest[]
      end
      if r.is_a?(Prism::ConstantReadNode) || r.is_a?(Prism::ConstantPathNode)
        name = r.slice.delete_prefix("::")
        k = @app.const(name, mod)
        if k.equal?(ENV)
          @outside = true
          return %i[[] fetch key? has_key? include?].include?(n.name) ? rest[] : "ENV.#{n.name}"
        end
        # What the process keeps under a key once it is worked out: as steady as the working out, when the key says all
        # that it hangs on.
        if defined?(Concurrent::Map) && k.instance_of?(Concurrent::Map) && %i[compute_if_absent fetch_or_store].include?(n.name) && n.block.is_a?(Prism::BlockNode)
          reads = ->(x) { x.nil? ? [] : (x.is_a?(Prism::LocalVariableReadNode) ? [x.name] : []) + x.compact_child_nodes.flat_map(&reads) }
          # (a name a block inside declares is that block's own: `reject { |k, _| ... }`)
          free = lambda do |x, bound|
            next [] if x.nil?
            next x.compact_child_nodes.flat_map { free[_1, bound + x.locals] } if x.is_a?(Prism::BlockNode) || x.is_a?(Prism::LambdaNode)
            (x.is_a?(Prism::LocalVariableReadNode) && !bound.include?(x.name) ? [x.name] : []) + x.compact_child_nodes.flat_map { free[_1, bound] }
          end
          more = free[n.block.body, n.block.locals] - reads[n.arguments]
          return "#{name} keeps what hangs on #{more[0]}, which its key does not say" if more.any?
          return for_good { rest[] }
        end
        # Anything else asked of a map or a store the process fills as it runs (its size, a key) is as it is just now.
        if (defined?(Concurrent::Map) && k.instance_of?(Concurrent::Map)) || (defined?(ActiveSupport::Cache::Store) && k.is_a?(ActiveSupport::Cache::Store))
          return "#{name}, which the process fills as it runs"
        end
        # Inside I18n.with_locale(x) { } the language is the one named, and so is a text asked for with `locale:`.
        if defined?(I18n) && k == I18n && n.name == :with_locale && n.block.is_a?(Prism::BlockNode)
          @tongue_named = @tongue_named.to_i + 1
          begin return rest[] ensure @tongue_named -= 1 end
        end
        if defined?(I18n) && k == I18n && many_tongues? && %i[t translate exists? locale l localize].include?(n.name)
          named = n.name != :locale && n.arguments&.arguments&.last.is_a?(Prism::KeywordHashNode) && n.arguments.arguments.last.elements.any? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped == "locale" }
          return "I18n.#{n.name}, which is in the page's language" unless named
        end
        if k.is_a?(Module)
          if k == Rails then return rails(n) || rest[] end
          @outside = true if %w[YAML Psych].include?(k.name)
          if @tree && TREE_TOOLS[k.name]&.include?(n.name) then @outside = true; return rest[] end
          return rest[] if TOOLS[k.name]&.include?(n.name) || %i[=== name to_s == !=].include?(n.name)
          return rest[] if n.name == :new && k.is_a?(Class) && defined?(Data) && (k < Data || k < Struct)
          o = @app.find_def(k, n.name, singleton: true) or return "#{name}.#{n.name}"
          was, @helpers = @helpers, false
          said = why(o, k)
          @helpers = was
          return said || rest[]
        end
        return "a change to #{name}" if CHANGE[n.name] || n.name.end_with?("!")
      elsif (root = rails_root(r))
        return rails(n, root) || rest[]
      end
      return "`#{n.name}` of what may be anything" unless plain[n.name] || member?(n.name) || (@tree && TREE[n.name])
      look(r, mod, d) || rest[]
    end
    # Rails.env.production?, Rails.configuration.x.shop.name, Rails.application.credentials.dig(:a, :b)
    def rails_root(n)
      n = n.receiver while n.is_a?(Prism::CallNode) && n.receiver.is_a?(Prism::CallNode)
      n if n.is_a?(Prism::CallNode) && %w[Rails ::Rails].include?(n.receiver&.slice)
    end
    def rails(n, root = n)
      @outside = true
      return "Rails.#{root.name}" unless %i[env root configuration application].include?(root.name)
      return if root.equal?(n) || root.name != :application
      first = n
      first = first.receiver until first.receiver.equal?(root)
      "Rails.application.#{first.name}" unless %i[config config_for credentials secret_key_base name].include?(first.name)
    end
    def member?(name) = (@@members ||= ObjectSpace.each_object(Class).select { |c| c < Data || c < Struct }.flat_map { _1.members rescue [] }.to_h { [_1, true] })[name]
    def writes(file, name)
      count = 0
      # Forgetting it (`@x = nil`) only makes it be worked out again, to the same.
      forgets = ->(n) { n = n.value while n.is_a?(Prism::InstanceVariableWriteNode); n.is_a?(Prism::NilNode) }
      walk = lambda do |n|
        count += 1 if !(n.is_a?(Prism::InstanceVariableWriteNode) && forgets.(n)) && (n.is_a?(Prism::InstanceVariableWriteNode) || n.is_a?(Prism::InstanceVariableOrWriteNode) || n.is_a?(Prism::InstanceVariableTargetNode) || n.is_a?(Prism::InstanceVariableAndWriteNode) || n.is_a?(Prism::InstanceVariableOperatorWriteNode)) && n.name == name
        count += 2 if n.is_a?(Prism::CallNode) && %i[instance_variable_set remove_instance_variable].include?(n.name)
        n.compact_child_nodes.each(&walk)
      end
      walk[@app.tree(file)]
      count
    end
  end

  class App
    def tree(file) = (@trees ||= {})[file] ||= Prism.parse_file(File.expand_path(file, @dir)).value
    def steady_helper(helpers, name)
      (@steady_helpers ||= {})[[helpers, name]] ||= begin
        d = find_def(helpers, name)
        [d ? Steady.new(self, helpers: true).why(d, helpers) : "no source"]
      end
      @steady_helpers[[helpers, name]][0].nil?
    end
    # A reader that class_attribute made: Ruby says it stands where class_attribute was called.
    def class_attribute?(at, name)
      return false unless at && Bor.there?(at[0])
      return true if at[0].end_with?("active_support/core_ext/class/attribute.rb", "active_support/class_attribute.rb")
      found = false
      walk = lambda do |n|
        found ||= n.is_a?(Prism::CallNode) && n.name == :class_attribute && n.location.start_line <= at[1] && n.location.end_line >= at[1] && n.arguments&.arguments&.any? { _1.is_a?(Prism::SymbolNode) && _1.unescaped == name.to_s }
        n.compact_child_nodes.each(&walk)
      end
      walk[tree(at[0])]
      found
    end
    # Whether code of the app that runs while it serves gives this setting another value.
    def sets?(name)
      @setters ||= begin
        found = {}
        walk = lambda do |n|
          case n
          when Prism::CallNode
            found[n.name.to_s.chomp("=").to_sym] = true if n.name.end_with?("=") && n.name.match?(/\A\w+=\z/)
            found[n.receiver.name] = true if n.receiver.is_a?(Prism::CallNode) && (Steady::CHANGE[n.name] || n.name.end_with?("!"))
          when Prism::CallOrWriteNode, Prism::CallAndWriteNode, Prism::CallOperatorWriteNode then found[n.read_name] = true
          end
          n.compact_child_nodes.each(&walk)
        end
        Dir[File.join(@dir, "{app,lib}/**/*.rb")].each { walk[Prism.parse_file(_1).value] }
        found
      end
      @setters.key?(name)
    end
    # Whether this method of a module is steady, and whether it reads anything outside the code.
    def steady(mod, name)
      (@steady ||= {})[[mod, name]] ||= begin
        d = find_def(mod, name, singleton: true)
        s = Steady.new(self)
        why = d ? s.why(d, mod) : "no source"
        why ? [false, why] : [true, s.outside]
      end
    end
  end

  # Plain settings: methods that only read them, class attributes, and what links carry by default.
  module Settings
    NIL = V.new(".None", :nil).freeze
    def class_call(me, n, args, used)
      k = me.type[1]
      return setting(k, n, args) || super unless k.is_a?(Module)
      if defined?(OpenSSL::HMAC) && k == OpenSSL::HMAC && n.name == :hexdigest && args.size == 3
        kind = expr(args[0]).lit.to_s.upcase.delete("-")
        nope("HMAC with #{kind}", n) unless %w[SHA256 SHA1].include?(kind)
        key = expr(args[1])
        # With a key made from the app's secret (key_generator.generate_key), which is held as it was asked for.
        if key.type == :hex_key
          data = need(settle(expr(args[2])), :to_str)
          nope("HMAC of #{show(data.type)}", n) unless %i[str safe].include?(data.type)
          return hold("cx.rt.hmac_hex_of(#{key.code}, #{data.code}, #{kind == "SHA1"})?", :str)
        end
        key, data = [key, expr(args[2])].map { |x| v = need(settle(x), :to_str); %i[str safe].include?(v.type) ? v : nope("HMAC of #{show(v.type)}", n) }
        return hold("cx.rt.hmac_hex(#{key.code}, #{data.code}, #{kind == "SHA1"})", :str)
      end
      return enum_words(from_ruby(k.public_send(n.name).to_h)) if enum_map?(k, n, args)
      return V.new("0", :rails_app) if k == Rails && n.name == :application && args.empty?
      return V.new("0", :rails_cache) if k == Rails && n.name == :cache && args.empty?
      setting(k, n, args) || (args.empty? && n.block.nil? && Module.instance_method(:name).bind_call(k) && config_object(k, n)) || super
    end
    def rails_app_call(me, n, args, used)
      return fact(["secret_base"], "the app's secret", n) if n.name == :secret_key_base && args.empty?
      return V.new("0", :key_generator) if n.name == :key_generator && args.empty? && !n.block
      # config_for(:plans): a settings file of the app, read where it is served like any other setting.
      if n.name == :config_for && args.size == 1 && (name = expr(args[0]).lit) && (name.is_a?(Symbol) || name.is_a?(String))
        ask = ["call", "Bor::Facts::Asks", "config_file", [name.to_s]]
        v = begin Facts::Asks.run(@app, ask) rescue nope("config_for(:#{name}): #{$!.message[0, 60]}", n) end
        return settled(v, ask, [], "config_for(:#{name})")
      end
      super
    end
    # Rails.application.key_generator.generate_key("salt", 32): the key the app's own generator gives, asked of the app at
    # every start like the keys of its cookies, and never written where the app is built. Only a salt and a length
    # that are written out; the key is good for an HMAC and nothing else here.
    def key_generator_call(_me, n, args, _used)
      return nil unless n.name == :generate_key && args.size == 2 && !n.block
      salt, size = args.map { expr(_1).lit }
      nope("generate_key with a salt or a length that is worked out", n) unless salt.is_a?(String) && size.is_a?(Integer)
      i = facts.value(["derived_key", salt, size.to_s], "a key made from the app's secret") or nope("a key made from the app's secret", n)
      V.new("cx.facts.text(#{i})", :hex_key)
    end
    def blood(t) = t == :hex_key ? "rt.S" : super
    def show(t) = { hex_key: "a key made from the app's secret", key_generator: "the app's key generator" }[t] || super
    # self::LIMIT: the constant of whoever self is.
    def on_constant_path_node(n)
      return super unless n.parent.is_a?(Prism::SelfNode)
      k = @fn.me && @fn.me.type.is_a?(Array) && %i[rel class].include?(@fn.me.type[0]) ? (@fn.me.type[0] == :rel ? @app.model(@fn.me.type[1]) : @fn.me.type[1]) : @fn.mod
      nope("the constant #{n.slice}", n) unless k.is_a?(Module) && k.const_defined?(n.name)
      # The same place, by its full name.
      name = "#{App.name_of(k)}::#{n.name}"
      constant(k.const_get(n.name), Prism.parse(name).value.statements.body[0])
    end
    # Rails.cache.fetch(key) { value }: a cache may be empty at any time, and then the block says what the value is.
    # What only the cache knows (read, exist?, increment) is asked of Rails.
    def rails_cache_call(_me, n, args, _used)
      return nil unless n.name == :fetch && n.block && args.any?
      o = args.last.is_a?(Prism::KeywordHashNode) ? args.last.elements.map { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) ? _1.key.unescaped : "**" } : []
      nope("Rails.cache.fetch with #{o.join(", ")}", n) if (o - %w[expires_in race_condition_ttl version force skip_nil namespace compress]).any?
      call_block(blk_of(n.block), [settle(expr(args[0]))])
    end
    # Incident.statuses
    def enum_map?(k, n, args) = args.empty? && k.is_a?(Class) && k < ActiveRecord::Base && !k.abstract_class? && k.defined_enums.any? { |name, _| name.pluralize == n.name.to_s } && !@app.find_def(k, n.name, singleton: true)
    def rel_call(me, n, args, used)
      c = me.type[1]
      k = @app.model(c)
      return enum_words(from_ruby(k.public_send(n.name).to_h)) if enum_map?(k, n, args)
      if n.name == :in_order_of && args.size == 2
        col = expr(args[0]).lit
        vals = expr(args[1])
        list = vals.lit.is_a?(Array) ? vals.lit : nope("in_order_of with a list that is worked out", n)
        nope("in_order_of(#{args[0].slice})", n) unless col.is_a?(Symbol) && cols(c).any? { _1.name == col.to_s } && !list.include?(nil)
        return hold("cx.rt.rel_where(#{me.code}, #{text("1=0")}, [])", me.type) if list.empty?
        en = k.defined_enums[col.to_s]
        sql = list.map { |x| x = en[x.to_s] || x if en; x.is_a?(Integer) ? x.to_s : "'#{x.to_s.gsub("'", "''")}'" }
        r = hold("cx.rt.rel_where(#{me.code}, #{text("#{cq(c, col)} IN (#{sql.join(", ")})")}, [])", me.type)
        return hold("cx.rt.rel_order(#{r.code}, #{text("CASE #{sql.each_with_index.map { |x, i| "WHEN #{cq(c, col)} = #{x} THEN #{i + 1}" }.join(" ")} END ASC")})", me.type)
      end
      super
    end
    def free_call(n, args, used)
      if n.name == :respond_to? && %i[controller view].include?(@fn.kind) && (r = respond_known(n, args)) then return r end
      super
    end
    def own(n, args) = (@fn.kind == :module && setting(@fn.mod, n, args)) || (@fn.kind == :view && helper_setting(n, args)) || class_attr(n, args) || super
    # A helper whose answer cannot differ between requests: Ruby works it out now, and it must be the same at the start.
    def helper_setting(n, args)
      return unless n.block.nil? && args.empty? && n.receiver.nil?
      note(:own, n.name, :view)
      helpers = Object.const_get(@fn.raw_cls)._helpers
      d = @app.find_def(helpers, n.name) or return
      return unless d.node.parameters.nil? && @app.steady_helper(helpers, n.name)
      v = begin
        helper_view.send(n.name)
      rescue StandardError
        return
      end
      r = from_ruby(v) or return
      facts.same(["helper_says", @fn.raw_cls, n.name.to_s], "the helper #{n.name}")
      r
    rescue Unsupported
      nil
    end

    def setting(mod, n, args)
      # A module may have a `name` of its own that takes something: its name as a module is asked of Module.
      called = Module.instance_method(:name).bind_call(mod) if mod.is_a?(Module)
      return unless called && n.block.nil? && !(n.respond_to?(:safe_navigation?) && n.safe_navigation?)
      return unless @app.find_def(mod, n.name, singleton: true)
      vals = written(args) or return
      ok, outside = @app.steady(mod, n.name)
      return unless ok
      return from_ruby(mod.send(n.name, *vals)) if !outside && defined?(Arel) && vals.any? { _1.is_a?(Arel::Attributes::Attribute) || _1.is_a?(Arel::Nodes::Node) }
      ask = ["call", called, n.name.to_s, vals.map { Facts::Asks.pack(_1) }]
      v = begin Facts::Asks.run(@app, ask) rescue return end
      return from_ruby(v) unless outside
      settled(v, ask, [], "#{called}.#{n.name}")
    rescue Unsupported
      nil
    end
    # Arguments whose values are known here.
    def written(args)
      named = {}
      list = args.flat_map do |a|
        if a.is_a?(Prism::KeywordHashNode)
          a.elements.each do |e|
            return nil unless e.is_a?(Prism::AssocNode) && e.key.is_a?(Prism::SymbolNode)
            v = known_value(e.value.is_a?(Prism::ImplicitNode) ? e.value.value : e.value) or return nil
            named[e.key.unescaped.to_sym] = v[0]
          end
          next []
        end
        known_value(a) || (return nil)
      end
      named.empty? ? list : [*list, named]
    end
    # [value], or nil when it is not known.
    def known_value(a)
      case a
      when Prism::StringNode then [a.unescaped]
      when Prism::SymbolNode then [a.unescaped.to_sym]
      when Prism::IntegerNode then [a.value]
      when Prism::TrueNode then [true]
      when Prism::FalseNode then [false]
      when Prism::NilNode then [nil]
      when Prism::LocalVariableReadNode
        v = @fn.vars[a.name] or return
        return [nil] if v.type == :nil
        [v.lit] if !opt?(v.type) && [Symbol, Integer, String, TrueClass, FalseClass].any? { v.lit.is_a?(_1) } && !v.parts
      when Prism::CallNode
        # arel_table[:gender]
        return unless a.slice.match?(/\A[\w:.]*arel_table\[/)
        v = expr(a)
        [v.lit] if v.type == :arel
      end
    end
    # A value read at the start. One of no simple kind has to be as it was at the build.
    def settled(v, ask, path, name)
      at = ["part", ask, path]
      case v
      when nil, String
        i = facts.value(at, name, "O") or nope(name)
        return V.new("cx.facts.opt(#{i})", [:opt, :str]) if v.nil? || !v.html_safe?
        nope("#{name}: a safe text")
      when true, false, Integer, Float then fact(at, name)
      when Hash
        nope("#{name}: a hash of this kind") unless v.keys.all?(Symbol)
        facts.same(["shape", ask, path], "the keys of #{name}")
        V.new(nil, :options, v.to_h { |k, x| [k, settled(x, ask, [*path, k.to_s], "#{name}[#{k}]")] })
      else
        if v.is_a?(Array) && v.any? && v.all?(String) then return fact(at, name) end
        r = from_ruby(v) or nope("#{name}, which is #{v.class}")
        facts.same(["plain", ask, path], name)
        r
      end
    end

    # The variables a block took with it from the place it was written in: before_action(-> { roles.include?(...) }).
    def closed_over(proc, node)
      used = []
      w = ->(n) { used << n.name if n.is_a?(Prism::LocalVariableReadNode); n.compact_child_nodes.each(&w) }
      w[node]
      b = proc.binding
      (used.uniq & b.local_variables).to_h do |k|
        v = b.local_variable_get(k)
        [k, from_ruby(v) || nope("#{k}, which is a #{v.class} from outside the block", node)]
      end
    end
    # What a page or a controller answers to is known here.
    def respond_known(n, args)
      name = args[0] && expr(args[0]).lit
      return unless name.is_a?(Symbol) || name.is_a?(String)
      all = args[1] && expr(args[1]).lit == true
      note(:responds, name.to_sym, all, view?)
      from_ruby(!!responds_here(@fn.raw_cls, name.to_sym, all, view?))
    end
    # A block is written out where it is called. One that calls itself has no end that way.
    def call_block(blk, args)
      return super unless blk.is_a?(Blk) && blk.node
      # |label, path| given one thing that may be a pair or a triple: taken apart as each kind it may be.
      if args.size == 1 && any?(args[0].type) && kinds_of(args[0].type).any? { arr?(_1) || tup?(_1) }
        ps = blk.node.parameters
        ps = ps.parameters if ps.is_a?(Prism::BlockParametersNode)
        return fan(args[0]) { |x| call_block(blk, [x]) } if ps.is_a?(Prism::ParametersNode) && ps.requireds.size + ps.optionals.size + (ps.rest ? 1 : 0) > 1
      end
      open = (@open_blocks ||= Hash.new(0).compare_by_identity)
      nope("a block that calls itself", blk.node) if open[blk.node] >= 2
      open[blk.node] += 1
      begin super ensure open[blk.node] -= 1 end
    end
    # The app's own configuration object: `def self.config = @config ||= Configuration.new`, filled at the start by an
    # initializer. What is read of it is asked again where the app is served.
    def config_object(mod, n)
      d = @app.find_def(mod, n.name, singleton: true) or return
      b = d.node.body
      b = b.body[0] if b.is_a?(Prism::StatementsNode) && b.body.size == 1
      return unless d.node.parameters.nil? && b.is_a?(Prism::InstanceVariableOrWriteNode) && b.value.is_a?(Prism::CallNode) && b.value.name == :new && b.value.arguments.nil?
      o = mod.send(n.name)
      return unless o.class.is_a?(Class) && !@app.framework?(Object.const_source_location(o.class.name)&.first.to_s)
      V.new(nil, :config_object, [mod, n.name, o])
    end
    def config_object_call(me, n, args, _used)
      mod, how, o = me.lit
      return nil unless args.empty? && n.block.nil? && o.respond_to?(n.name)
      # A plain reader, which no code of the app writes to once it serves.
      return nil if @app.find_def(o.class, n.name) || o.method(n.name).arity != 0 || !o.instance_variable_defined?(:"@#{n.name}") || @app.sets?(n.name)
      v = o.public_send(n.name)
      settled(v, ["config", mod.name, how.to_s, n.name.to_s], [], "#{mod.name}.#{how}.#{n.name}")
    end

    # class_attribute: its reader on the class and on what is made of it.
    def class_attr(n, args)
      return unless args.empty? && n.receiver.nil? && %i[controller view model relation].include?(@fn.kind)
      c = %i[model relation].include?(@fn.kind) ? @fn.me && @fn.me.type.is_a?(Array) && @app.model(@fn.me.type[1]) : (note(:cattr, n.name); Object.const_get(@fn.raw_cls))
      return unless c.is_a?(Class) && c.respond_to?(n.name) && c.method_defined?(n.name) | c.private_method_defined?(n.name)
      return if view? && !c._helper_methods.include?(n.name)
      return unless @app.class_attribute?(c.method(n.name).source_location, n.name)
      v = c.public_send(n.name)
      r = (from_ruby(v) rescue nil) or return
      facts.same(["class_attr", c.name, n.name.to_s], "#{c.name}.#{n.name}")
      r
    end

    # Current.settings ||= {}: a hash that is kept for the request and filled as it goes. What is put into it, under this
    # name or another, says what it holds.
    def current_get(k, a, n) = rooted(super, k, a)
    def rooted(v, k, a) = v.type == :nil ? v : V.new(v.code, v.type, v.lit, v.parts, [:ivar, k.name, a])
    def current_set(k, a, v, n) = super(k, a, v.type == :options ? real(v) : v, n)
    def on_call_or_write_node(n)
      r = super
      k = (n.receiver.is_a?(Prism::ConstantReadNode) || n.receiver.is_a?(Prism::ConstantPathNode)) && @app.const(n.receiver.slice.delete_prefix("::"), @fn.mod)
      k.is_a?(Class) && k < ActiveSupport::CurrentAttributes ? rooted(r, k, n.read_name) : r
    end
    def typed_call(me, n, args, used)
      if n.name == :intersect? && args.size == 1 && (arr?(bare(me.type)) || tup?(bare(me.type)))
        me = need(me, :intersect?)
        both = typed_call(me, Hashes::Rewritten.new(n, args, nil, :&), args, true) || nope("intersect? on #{show(me.type)}", n)
        none = typed_call(both, Hashes::Rewritten.new(n, [], nil, :empty?), [], true)
        return V.new("!(#{none.code})", :bool)
      end
      if me.root && hash?(bare(me.type)) && %i[[]= store].include?(n.name) && args.size == 2
        _, (a, b) = lines { [settle(expr(args[0])), real(expr(args[1]))] }
        was = @types[me.root]
        learn(me.root, [:hash, a.type, b.type]) unless [a.type, bare(b.type)].include?(:never)
        return b if @types[me.root] != was
      end
      super
    end

    # Two objects that were there when the app started: whether they are equal is known.
    def equal(a, b, no)
      if a.type.is_a?(Array) && a.type[0] == :inst && b.type.is_a?(Array) && b.type[0] == :inst && !a.lit.nil? && !b.lit.nil? && @known&.key?(a.lit) && @known.key?(b.lit) && !@app.find_def(a.lit.class, :==)
        return from_ruby((a.lit == b.lit) != no)
      end
      super
    end

    # A parameter that is given another value outright, not in a branch or a loop, is a new variable from there on: it may
    # be of another kind, and what the method was called with stays known up to there.
    def on_local_variable_write_node(n)
      x = n.value
      x = x.body.body[0] while x.is_a?(Prism::ParenthesesNode) && x.body.is_a?(Prism::StatementsNode) && x.body.body.size == 1
      if x.is_a?(Prism::CallOrWriteNode) && @fn.kind != :middleware
        x = expr(x)
        r = super(Write.new(n.name, given(x, n), n.location))
        @fn.vars[n.name].root = x.root if x.root
        return r
      end
      v = @fn.vars[n.name]
      return super if @fn.kind == :middleware || v.nil? || v.parts || v.code != "v_#{n.name}" || @fn.hoisted.key?(n.name) || !once_given?(n)
      own = :"#{n.name}_#{n.location.start_offset}__"
      x = expr(n.value)
      r = super(Write.new(own, given(x, n), n.location))
      @fn.vars[n.name] = @fn.vars.delete(own)
      r
    end
    def once_given?(n)
      d = @fn.def_node or return false
      ps = d.respond_to?(:parameters) && d.parameters
      return false unless ps.is_a?(Prism::ParametersNode)
      names = [*ps.requireds, *ps.optionals, *ps.keywords].filter_map { _1.name if _1.respond_to?(:name) }
      names.include?(n.name) && !given_deep(d).include?(n.name)
    end

    # "#{e.class}: #{e.message}"
    def to_text(p, *more)
      p = caught_class_call(p, Prism.parse("x.name").value.statements.body[0], [], true) if p.type == :caught_class
      p = settle(date_call(p, Prism.parse("x.to_s").value.statements.body[0], [], true)) if p.type == :date
      p = settle(ztime_call(p, Prism.parse("x.to_s").value.statements.body[0], [], true)) if p.type == :ztime
      p = caught_call(p, Prism.parse("x.message").value.statements.body[0], [], true) if p.type == :caught
      super
    end

    # ---------- links ----------

    # What the app's own default_url_options gives every link here: [host, protocol, port], or nil when it gives nothing.
    # Links that would carry more (a language, say) are made by Rails.
    def link_rules
      note(:links)
      cls = @fn.raw_cls
      return @rules[cls] if (@rules ||= {}).key?(cls)
      c = Object.const_get(cls)
      d = @app.find_def(c, :default_url_options)
      @rules[cls] = d && c
    end
    def link_for(r, vals, opts, full: false)
      return super unless %i[controller view].include?(@fn.kind) && (c = link_rules)
      d = @app.find_def(c, :default_url_options)
      key = shared_key([:links, d.file, d.node.location.start_line], c.name, @fn.raw_action)
      f = "links_of_#{fn_id(key)}"
      function(key, f, args: {}, file: d.file, cls: c.name, mod: c, kind: :controller, action: @fn.raw_action) do
        o = url_options(d.node.body, d, c)
        # Worked out here, with what the request gives (compact_blank): the base is kept for the link.
        if o.key?(:blank_is_request)
          emit "cx.rt.link_own = #{link_base(o).code}"
          o = { own_base: true }
        end
        (@bases ||= {})[key] = o
        NIL
      end
      emit "let _ = #{f}(mut cx)?"
      return super unless full
      o = @bases&.[](key) || {}
      v = super(r, vals, opts, full: false)
      settle(V.new(nil, :str, nil, [link_base(o), v]))
    end
    def link_base(o)
      return hold("cx.rt.link_own", :str) if o[:own_base]
      if o.key?(:blank_is_request)
        o = o.except(:blank_is_request)
        some = lambda do |k|
          v = o[k] or next "Option<rt.S>.None"
          v = settle(v)
          next "Option<rt.S>.None" if v.type == :nil
          t = bare(v.type)
          nope("default_url_options #{k} of #{show(v.type)}") unless %i[str safe].include?(t) || (k == :port && t == :int)
          v = held(v)
          x = tmp
          as = ->(c) { t == :int ? "cx.rt.digits_str(#{c}, 1)" : c }
          opt?(v.type) ? "(match #{v.code} { .Some(#{x}) => Option<rt.S>.Some(#{as.(x)}), .None => .None })" : "Option<rt.S>.Some(#{as.(v.code)})"
        end
        return hold("cx.rt.link_base_or_own(#{some.(:protocol)}, #{some.(:host)}, #{some.(:port)})?", :str)
      end
      return hold("cx.rt.str(cx.rt.base)", :str) if o.empty?
      nope("default_url_options without all of host, protocol and port") unless %i[host protocol port].all? { o.key?(_1) }
      port = o[:port].type == :nil ? "Option<rt.S>.None" : opt?(o[:port].type) ? o[:port].code : ".Some(#{settle(V.new(nil, :str, nil, [o[:port]])).code})"
      hold("cx.rt.link_base(#{need(o[:protocol], :to_s).code}, #{need(o[:host], :to_s).code}, #{port})?", :str)
    end
    # The hash an expression gives, when only its plainest outcome need be known: a choice between nothing and something
    # is nothing, or the page is Rails' to make.
    def url_options(n, d, c)
      n = n.body[0] while (n.is_a?(Prism::StatementsNode) && n.body.size == 1) || (n.is_a?(Prism::ParenthesesNode) && n.body.is_a?(Prism::StatementsNode) && (n = n.body))
      within = ->(x) { url_options(x, d, c) }
      case n
      when Prism::HashNode
        h = expr(n).lit
        more = h.keys - %i[host protocol port path_params]
        nope("default_url_options with #{more.join(", ")}", n) if more.any?
        nope("default_url_options with path_params", n) if h[:path_params]
        h
      when Prism::IfNode, Prism::UnlessNode
        cond = truth(expr(n.predicate))
        cond = "!(#{cond})" if n.is_a?(Prism::UnlessNode)
        yes, no = n.statements, (n.is_a?(Prism::IfNode) ? n.subsequent : n.else_clause)&.statements
        bare = ->(x) { x.nil? || (x.body.size == 1 && x.body[0].is_a?(Prism::HashNode) && x.body[0].elements.empty?) }
        if cond == "true" then yes ? within[yes] : {}
        elsif %w[false !(true)].include?(cond) then no ? within[no] : {}
        elsif bare[yes] && no then front_said("!(#{cond})", no) || emit("if !(#{cond}) { fail cx.rt.elsewhere(\"links with options of their own\") }"); {}
        elsif bare[no] && yes then front_said(cond, yes) || emit("if #{cond} { fail cx.rt.elsewhere(\"links with options of their own\") }"); {}
        else nope("default_url_options of two kinds", n) end
      when Prism::CallNode
        return within[n.receiver].merge(within[n.arguments.arguments[0]]) if n.name == :merge && n.receiver && n.arguments&.arguments&.size == 1
        # `.compact_blank`: what is blank is left out, and the link takes the request's own (url_options).
        return within[n.receiver].merge(blank_is_request: true) if n.name == :compact_blank && n.receiver && !n.arguments && !n.block
        if (n.receiver.nil? || n.receiver.is_a?(Prism::SelfNode)) && n.arguments.nil? && (o = @app.find_def(c, n.name)) && o.node.parameters.nil?
          return url_options(o.node.body, o, c)
        end
        return {} if n.receiver.nil? && n.name == :super
        v = expr(n)
        nope("default_url_options from #{n.slice[0, 40]}", n) unless v.type == :options
        more = v.lit.keys - %i[host protocol port]
        nope("default_url_options with #{more.join(", ")}", n) if more.any?
        v.lit
      when Prism::ForwardingSuperNode, Prism::SuperNode then {}
      else nope("this default_url_options", n) end
    end

    # `{ path_params: { locale: "fr" } }` on a condition: every link to a route with that part has it there, and no
    # other link is changed by it (Rails keeps path_params out of the query). The request notes it.
    def front_said(cond, branch)
      h = branch.body.size == 1 && branch.body[0]
      return false unless h.is_a?(Prism::HashNode) && h.elements.size == 1 && (e = h.elements[0]).is_a?(Prism::AssocNode) && e.key.is_a?(Prism::SymbolNode) && e.key.unescaped == "path_params"
      inner = e.value
      return false unless inner.is_a?(Prism::HashNode) && inner.elements.size == 1 && (i = inner.elements[0]).is_a?(Prism::AssocNode) && i.key.is_a?(Prism::SymbolNode)
      code, v = lines { x = held(settle(expr(i.value))); %i[str sym].include?(bare(x.type)) ? x : nope("path_params of #{show(x.type)}", i) }
      emit "if #{cond} {"
      @fn.lines.concat(code)
      # One that is nil names nothing.
      emit(opt?(v.type) ? "if #{v.code} is .Some(x) { cx.rt.front_said(#{text(i.key.unescaped)}, x) }" : "cx.rt.front_said(#{text(i.key.unescaped)}, #{v.code})")
      emit "}"
      true
    rescue Unsupported => e
      STDERR.puts "front_said: #{e.message} #{e.at}" if ENV["NOPE_FRONT"]
      false
    end

    # polymorphic_path(record): the address of the route named after its class.
    def do_polymorphic_path(n, args) = polymorphic(n, args, false)
    def do_polymorphic_url(n, args) = polymorphic(n, args, true)
    def polymorphic(n, args, full)
      vals, opts = arguments(args)
      v = settle(vals[0])
      nope("polymorphic_path of #{show(v.type)}", n) unless vals.size == 1
      v = need(v, :to_model)
      return fan(v) { |x| x.type == :nil ? nope("polymorphic_path of nil", n) : polymorphic_to(x, opts, full, n) } if any?(v.type)
      polymorphic_to(v, opts, full, n)
    end
    def polymorphic_to(v, opts, full, n)
      nope("polymorphic_path of #{show(v.type)}", n) unless v.type.is_a?(Array) && v.type[0] == :obj && (opts.keys & %i[action routing_type]).empty?
      key = @app.model(v.type[1]).model_name.singular_route_key
      r = route_named(key) or nope("no route for a #{v.type[1]}", n)
      settle(link_for(r, [v], opts, full:))
    end

    # The engine's or the app's own addresses by name: main_app.root_path.
    def do_main_app(_n, args) = args.empty? ? V.new("0", :main_app) : nil
    def main_app_call(_me, n, args, _used) = route_call(n.name.to_s, args)

    # The query of a link from a hash of the program, beside the options written out.
    def late_query(r, late, opts)
      mine = r.segs.flat_map { _1.scan(/[:*](\w+)/).flatten }
      own = %w[host protocol port subdomain domain tld_length trailing_slash anchor only_path params path_params script_name original_script_name relative_url_root format controller action use_route routing_type user password _recall] + r.segs.filter_map { _1[1..] if _1.start_with?("?") }
      list = new_list(:str)
      put = ->(k, v) do
        v = settle(v)
        next fan(v, effect: true) { |x| x.type == :nil ? NIL : (put.(k, x); NIL) } if any?(v.type)
        if opt?(v.type)
          v = held(v)
          x = tmp
          code, = lines { put.(k, V.new(x, v.type[1])) }
          emit "if #{v.code} is .Some(#{x}) {"
          @fn.lines.concat(code)
          emit "}"
          next
        end
        # A hash or a list in a query: `scope[a]=1`, `ids[]=1&ids[]=2`. One with nothing in it is not written.
        if hash?(v.type)
          next if void?(v.type[1])
          walk(held(v)) do |k2, x|
            k2 = settle(k2)
            nope("a query with a hash named by #{show(k2.type)}") unless %i[str sym].include?(k2.type)
            name = hold(settle(V.new(nil, :str, nil, [k, "%5B", hold("form_part(mut cx, #{k2.code})", :str), "%5D"])).code, :str)
            none = -> { emit "#{slot(arrays(:str), list)}.push(#{settle(V.new(nil, :str, nil, [name, nil.to_query("a").delete_prefix("a")])).code})" }
            x = settle(x)
            if any?(x.type) then fan(x, effect: true) { |y| y.type == :nil ? none.() : put.(name, y); NIL }
            elsif x.type == :nil then none.()
            elsif opt?(x.type) then some(held(x), none) { |y| put.(name, y) }
            else put.(name, x) end
          end
          next
        end
        if arr?(v.type)
          next if v.type[1] == :nil
          whole = tmp
          emit "let #{whole}: rt.S = #{zero(:str)}"
          walk(held(v)) do |x|
            nope("a query with a list of #{show(x.type)}") unless %i[int str sym].include?(x.type)
            s = settle(typed_call(x, Prism.parse("x.to_s").value.statements.body[0], [], true))
            emit "#{whole} = #{settle(V.new(nil, :str, nil, [hold("(if #{whole}.len() == 0 { #{zero(:str)} } else { #{text("&")} })", :str).then { |amp| V.new(nil, :str, nil, [V.new(whole, :str), amp]) }, k, "%5B%5D=", hold("form_part(mut cx, #{s.code})", :str)])).code}"
          end
          emit "if #{whole}.len() > 0 { #{slot(arrays(:str), list)}.push(#{whole}) }"
          next
        end
        nope("a query of #{show(v.type)}") unless %i[int str sym nil bool date].include?(bare(v.type))
        s = settle(typed_call(v, Prism.parse("x.to_s").value.statements.body[0], [], true))
        emit "#{slot(arrays(:str), list)}.push(#{settle(V.new(nil, :str, nil, [k, "=", hold("form_part(mut cx, #{s.code})", :str)])).code})"
      end
      late && walk(late) do |k, v|
        k = settle(k)
        # One of several kinds: a text or a word names it; what anything else would write is Rails' to say.
        k = settle(fan(k) { |x| %i[str sym].include?(x.type) ? V.new(x.code, :str) : nope("a query named by #{show(x.type)}") }) if any?(k.type)
        k = there_or_rails(k, "a query with a name that is nil") if opt?(k.type)
        nope("a query named by #{show(k.type)}") unless %i[str sym].include?(k.type)
        emit "if #{own.uniq.map { "cx.rt.reads(#{k.code}, #{q(_1)})" }.join(" || ")} { fail cx.rt.elsewhere(\"a link with an option of its own\") }"
        code, = lines { put.(hold("form_part(mut cx, #{k.code})", :str), v) }
        emit "if !(#{(mine.map { "cx.rt.reads(#{k.code}, #{q(_1)})" } + ["false"]).join(" || ")}) {"
        @fn.lines.concat(code)
        emit "}"
      end
      opts.each do |k, v|
        next put.(from_ruby(CGI.escape(k.to_s)), v) unless opt?(v.type)
        v = held(settle(v))
        x = tmp
        code, = lines { put.(from_ruby(CGI.escape(k.to_s)), V.new(x, v.type[1])) }
        emit "if #{v.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "}"
      end
      hold("cx.rt.query_of(#{slot(arrays(:str), list)}.clone())", :str)
    end

    # request.query_parameters: what is asked of it by names written in the code.
    def query_params_call(_me, n, args, _used)
      names = arguments(args)[0].map { |a| (a.lit || nope("a query parameter whose name is worked out", n)).to_s }
      case n.name
      when :[] then hold("cx.rt.query_text(#{q(names[0])})?", [:opt, :str])
      when :key?, :has_key?, :include? then V.new("(cx.rt.query_text(#{q(names[0])})? is .Some(_))", :bool)
      when :slice
        h = hash_new(:str, [:opt, :str])
        names.each do |k|
          v = tmp
          emit "let #{v} = cx.rt.query_text(#{q(k)})?"
          emit "if #{v} is .Some(_) {"
          hash_put(h, from_ruby(k), V.new(v, [:opt, :str]))
          emit "}"
        end
        h
      end
    end

    # ---------- what Turbo writes ----------

    # turbo_stream_from: the names of what is listened to, signed with the app's key.
    def write_tag_turbo_stream_from(n, args, _block)
      vals, named = arguments(args)
      nope("turbo_stream_from without a name", n) if vals.empty?
      names = vals.map { |v| stream_word(v, n) }
      word = settle(V.new(nil, :str, nil, names.flat_map { [":", _1] }.drop(1)))
      word = named_stream(word, n)
      channel = named.delete(:channel)
      nope("turbo_stream_from with a channel that is worked out", n) if channel && channel.lit.nil? && !(channel.type.is_a?(Array) && channel.type[0] == :class)
      signed = hold("cx.rt.signed_word(#{word.code}, #{fact(["stream_key"], "the key Turbo signs with", n).code})?", :str)
      o = named.merge(channel: from_ruby(channel ? (channel.lit || channel.type[1].name).to_s : "Turbo::StreamsChannel"), "signed-stream-name": signed)
      page "<turbo-cable-stream-source"
      attrs(o)
      page "></turbo-cable-stream-source>"
    end
    # An app may put a mark of its own before every name (it shares a cable server with others): a version of its own of
    # Turbo's stream_name_from. What it does is seen from samples, here and again where the app is served.
    def named_stream(word, n)
      rule = Facts::Asks.stream_rule(@app) or nope("turbo_stream_from, whose names the app makes another way", n)
      facts.same(["stream_rule"], "how the app names its streams")
      mark, once = rule
      return word if mark.empty?
      word = held(word)
      whole = "cx.rt.of([#{text(mark)}, #{word.code}])"
      hold(once ? "(if cx.rt.begins_with(#{word.code}, #{q(mark)}) { #{word.code} } else { #{whole} })" : whole, :str)
    end
    def stream_word(v, n)
      # A list is its names with colons between.
      return settle(V.new(nil, :str, nil, v.parts[1].flat_map { [":", stream_word(_1, n)] }.drop(1))) if v.parts && v.parts[0] == :list && v.parts[1].any?
      v = v.type.is_a?(Array) && v.type[0] == :splat_of ? V.new(v.code, v.type[1]) : settle(v)
      v = need(v, :to_param) if opt?(v.type) && arr?(v.type[1])
      return fan(v) { |x| x.type == :nil ? nope("a stream named by nil", n) : V.new(stream_word(x, n).code, :str) } if any?(v.type)
      if v.type.is_a?(Array) && v.type[0] == :arr && v.type[1] != :nil
        words = new_list(:str)
        walk(v) { |x| w = stream_word(x, n); emit "#{slot(arrays(:str), words)}.push(#{w.code})" }
        return settle(typed_call(words, Prism.parse("x.join(':')").value.statements.body[0], Prism.parse("x.join(':')").value.statements.body[0].arguments.arguments, true))
      end
      v = need(v, :to_param)
      return v if %i[str sym].include?(v.type)
      return settle(V.new(nil, :str, nil, [v])) if v.type == :int
      nope("a stream named by #{show(v.type)}", n) unless v.type.is_a?(Array) && v.type[0] == :obj && defined?(GlobalID)
      v = held(v)
      at = "gid://#{GlobalID.app}/#{@app.model(v.type[1]).name}/"
      id = need(V.new("#{rec(v)}.c_id", [:opt, :int]), :to_gid_param)
      hold("cx.rt.gid_word(#{settle(V.new(nil, :str, nil, [at, id])).code})", :str)
    end
    # render(joined ? "a" : "b", ...): one of two, each known.
    def write_tag_render(n, args, block)
      x = args[0]
      x = x.body.body[0] while x.is_a?(Prism::ParenthesesNode) && x.body.is_a?(Prism::StatementsNode) && x.body.body.size == 1
      if x.is_a?(Prism::IfNode) && x.subsequent.is_a?(Prism::ElseNode) && x.statements&.body&.size == 1 && x.subsequent.statements&.body&.size == 1
        c = truth(settle(expr(x.predicate)))
        a, = lines { write_tag_render(n, [x.statements.body[0], *args.drop(1)], block) }
        b, = lines { write_tag_render(n, [x.subsequent.statements.body[0], *args.drop(1)], block) }
        emit "if #{c} {"
        @fn.lines.concat(a)
        emit "} else {"
        @fn.lines.concat(b)
        emit "}"
        return NIL
      end
      super
    end

    # ---------- the kind of body that was sent ----------

    def body_mime_call(_me, n, args, _used)
      return nil unless %i[symbol to_sym ref].include?(n.name) && args.empty?
      f = "body_symbol"
      @fns[[:plain, f]] ||= ["fn body_symbol(mut cx: Cx) -> Option<rt.S> needs { #{Compiler::NEEDS} } {", "let .Some(h) = cx.rt.header(\"content-type\") else { return .None }", "let all = cx.rt.owned(h)",
        "let n = std.num.min(std.text.find_byte_in(all, 0, all.len(), ';'), std.text.find_byte_in(all, 0, all.len(), ','))", "let t = std.text.ascii_lower_str(std.text.trim_view(all[0..n]).to_owned())",
        *Mime::LOOKUP.filter_map { |s, m| "if t == #{q(s)} { return .Some(#{text(m.symbol)}) }" if m.symbol }, ".None", "}"]
      (@headers ||= {})["content-type"] = true
      hold("body_symbol(mut cx)", [:opt, :sym])
    end

    # ---------- the address the page was found by ----------

    def routes_here = @app.routes.select { _1.controller == Object.const_get(@fn.cls).controller_path && _1.action == @fn.action }
    def path_params_call(_me, n, args, _used)
      return nil unless %i[[] fetch key?].include?(n.name) && args.size == 1
      asked = expr(args[0])
      rs = routes_here
      if asked.lit.nil? && n.name == :key? && rs.any?
        # Which of the names in this page's address it is, when the page runs.
        asked = held(need(settle(asked), :key?))
        nope("a path parameter named by #{show(asked.type)}", n) unless asked.type == :sym
        names = rs.map { |r| (%w[controller action] + r.defaults.to_h.keys.map(&:to_s) + r.segs.reject { _1.start_with?("?") }.flat_map { |s| s.scan(/[:*](\w+)/).flatten }).uniq.sort }.uniq
        nope("a path parameter whose name is worked out, of a page with several addresses", n) unless names.size == 1
        emit "if cx.rt.reads(#{asked.code}, \"format\") { fail cx.rt.elsewhere(\"whether the address says a format\") }"
        return V.new("cx.rt.one_of(#{asked.code}, [#{names[0].map { q(_1) }.join(", ")}])", :bool)
      end
      k = asked.lit or nope("a path parameter whose name is worked out", n)
      k = k.to_s
      nope("the path parameter #{k}", n) if rs.empty? || %w[controller action].include?(k) || rs.any? { |r| r.defaults.to_h.transform_keys(&:to_s).key?(k) || r.segs.any? { |s| !s.start_with?("?") && s.match?(/[:*]#{k}\b/) } || r.format.to_s == k }
      # An optional part in front: there when the address was written with it.
      return(n.name == :key? ? V.new("false", :bool, false) : NIL) unless rs.any? { |r| r.segs[0] == "?#{k}" }
      got = hold("cx.rt.front_of(#{text(k)})", [:opt, :str])
      n.name == :key? ? V.new("#{got.code}.is_some()", :bool) : got
    end
  end

  # How a setting is asked for again at the start.
  module Facts::Asks
    module_function
    def stream_key(_app) = Turbo.signed_stream_verifier_key
    STREAMS = [["a"], ["a", "b"], ["Z2lkOi8vYS9CLzE", "news"], ["b:c", "d"], [%w[a b], "c"], ["\u00e9\u{1f600}"], ["A" * 200], ["1"]].freeze
    # The mark the app puts before the names of its streams, and whether a name that has it is left alone; nil for
    # anything else it does with them.
    def stream_rule(_app)
      k = Turbo::StreamsChannel
      return nil unless k.method(:signed_stream_name).source_location[0].match?(%r{/gems/turbo-rails-})
      name = ->(list) { k.send(:stream_name_from, list).to_s }
      mark = name.(["a"]).delete_suffix("a")
      return nil unless STREAMS.all? { |l| name.(l) == mark + l.flatten.join(":") }
      return ["", false] if mark.empty?
      again = name.([mark + "x"])
      again == mark + "x" ? [mark, true] : again == mark + mark + "x" ? [mark, false] : nil
    rescue StandardError
      nil
    end
    def secret_base(_app) = Rails.application.secret_key_base
    def config_file(name) = Rails.application.config_for(name.to_sym).to_h
    def pack(v) = v.is_a?(Symbol) ? { "sym" => v.to_s } : v.is_a?(Hash) ? { "named" => v.map { |k, x| [k.to_s, pack(x)] } } : v
    def unpack(v) = v.is_a?(Hash) ? (v["sym"] ? v["sym"].to_sym : v["named"].to_h { |k, x| [k.to_sym, unpack(x)] }) : v
    def run(_app, ask)
      list = ask[3].map { unpack(_1) }
      named = list.last.is_a?(Hash) ? list.pop : {}
      Object.const_get(ask[1]).send(ask[2], *list, **named)
    end
    def config(_app, mod, how, name) = Object.const_get(mod).send(how).public_send(name)
    def config_ivar(_app, mod, how, name) = Object.const_get(mod).send(how).instance_variable_get(name)
    def part(app, ask, path) = path.reduce(ask[0] == "config" ? config(app, *ask[1..]) : ask[0] == "config_ivar" ? config_ivar(app, *ask[1..]) : ask[0] == "config_for" ? config_for(app, ask[1]) : run(app, ask)) { |v, k| v.fetch(k.to_sym) }
    def shape(app, ask, path) = (v = part(app, ask, path)).is_a?(Hash) ? v.keys.map(&:to_s) : v.class.name
    def plain(app, ask, path) = tell(part(app, ask, path))
    def constant(_app, name) = tell(Object.const_get(name))
    def helper_says(_app, c, name) = tell(Object.const_get(c).helpers.send(name))
    def class_attr(_app, c, name) = tell(Object.const_get(c).public_send(name))
    # A value as something that reads the same at every start. A thing met again inside itself says only what it is.
    def tell(v, inside = {}.compare_by_identity)
      case v
      when nil, true, false, Module, Symbol, Numeric, String then nil
      else
        return ["again", v.class.name] if inside[v]
        inside = inside.merge(v => true)
      end
      case v
      when String, Integer, Float, true, false, nil then v
      when Symbol then { "sym" => v.to_s }
      when Array then v.map { tell(_1, inside) }
      when Set then [ "set", *v.map { tell(_1, inside) } ]
      when Hash then v.map { |k, x| [tell(k, inside), tell(x, inside)] }
      when ActiveSupport::Duration then ["seconds", v.to_f]
      when Module then v.name
      when Regexp then v.inspect
      when Data, Struct then [v.class.name, tell(v.to_h, inside)]
      else v.instance_variables.empty? ? v.class.name : [v.class.name, v.instance_variables.map { [_1.to_s, tell(v.instance_variable_get(_1), inside)] }] end
    end
  end
  class Compiler
    prepend Settings
  end
end
