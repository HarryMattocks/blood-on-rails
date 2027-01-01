module Bor
  # Objects of the app's own classes. An object is a number: its place in the pool of its class, where its instance
  # variables stand side by side, each with the type the compiler found for it. Pools are cut back when the answer is
  # sent, like the records'. Objects that constants hold are put at the bottom of the pools once, when the program
  # starts, and stay there; nothing may change them afterwards.
  module Objects
    NIL = V.new(".None", :nil).freeze
    def run
      super do
        @rows, @known, @insts, @pools, @tups, @unions, @made_consts = {}, {}.compare_by_identity, {}, {}, {}, {}, {}
        @kept, @of_const = {}.compare_by_identity, {}.compare_by_identity
        yield
        consts_fn
      end
    end

    # A class of the app's own, whose objects compiled code may make. An object that was there when the app started (in
    # a constant, or kept by a module) may also be of a gem's class: `gems` allows those.
    def app_class?(k, gems = false)
      return false unless k.is_a?(Class) && k.name && !@app.model?(k)
      ((@app_class ||= {})[gems] ||= {}).fetch(k) do
        f = Object.const_source_location(k.name)&.first
        @app_class[gems][k] = !!(f && Bor.there?(f) && (gems || !f.include?("/gems/")) && !f.start_with?(RbConfig::CONFIG["rubylibdir"]) && !@app.framework?(f) && !(k < Exception) && !(k < ActiveRecord::Base) && !(defined?(ActiveSupport::CurrentAttributes) && k < ActiveSupport::CurrentAttributes) &&
          !(defined?(ActionController::Metal) && k < ActionController::Metal) && !(defined?(ActiveJob::Base) && k < ActiveJob::Base) && !(defined?(ActionMailer::Base) && k < ActionMailer::Base))
      end
    end
    def data?(k) = !!(defined?(Data) && k < Data)
    def struct?(k) = !!(k < Struct)
    def members(k) = data?(k) || struct?(k) ? k.members : []
    def klass(t) = Object.const_get(t[1])
    def inst?(t) = t.is_a?(Array) && t[0] == :inst
    def opool(c) = (@insts[c] = true; "cx.o_#{flat(c).underscore}")
    def field(v, name) = "#{opool(v.type[1])}[#{v.code}.to_u64()].f_#{member_name(name)}"
    # A member may end in a question mark (Struct.new(:success?, :error)): no name in Blood does.
    def member_name(name) = name.to_s.delete("@").sub(/\?\z/, "__q")
    def fields(c) = @types.keys.select { _1[0] == :ivar && _1[1] == c && @types[_1] }.map { _1[2] }.sort
    def blood(t) = inst?(t) || (t.is_a?(Array) && %i[tup hash].include?(t[0])) ? "u32" : t == :rails_env || t == :caught ? "rt.S" : t == :caught_class ? "u32" : super
    def show(t) = inst?(t) ? t[1] : super

    def fresh(c) = (opool(c); hold("o_new_#{flat(c)}(mut cx)", [:inst, c]))
    def get_field(me, name)
      # Of an object that was there when the app started and is not changed while serving: what it holds is known.
      # One that is changed has its value for the request (kept.rb).
      lasting!(me.type[1], name) if @thawed&.key?([me.type[1], name])
      if lasting?(me.type[1], name)
        lasting_in(held(me), name)
        t = @types[[:ivar, me.type[1], name]] or return NIL
        return V.new(field(held(me), name), opt(t))
      end
      if me.lit && !me.lit.is_a?(Module) && me.lit.class.name == me.type[1] && @known.key?(me.lit)
        x = me.lit
        val = members(x.class).any? ? (x.to_h[name.to_s.delete("@").to_sym]) : x.instance_variable_get(name)
        v = from_ruby(val)
        return v if v && (static?(v) || !v.lit.nil? || v.type == :nil || v.parts)
        # A list of locks (one taken by a number worked out from a key): any of them is the same here.
        return V.new(nil, :lock_list, val.size) if v.nil? && val.is_a?(Array) && !val.empty? && val.all? { lock?(_1) }
        nope("#{name} of #{me.type[1]}, which is a #{val.class}") if v.nil?
      end
      t = @types[[:ivar, me.type[1], name]] or return NIL
      V.new(field(me, name), opt(t))
    end
    # Only while an object is being made (`init`) may a Data or a constant's object take a value.
    def set_field(me, name, v, node = nil, init: false)
      v = real(v)
      c = me.type[1]
      learn([:ivar, c, name], bare(v.type)) unless v.type == :nil
      t = @types[[:ivar, c, name]] or return v
      emit "if #{opool(c)}[#{me.code}.to_u64()].fz { fail cx.rt.raise(.Error, #{q("can't modify frozen #{c}")}) }" unless init
      lasting = !init && lasting!(c, name)
      me = held(me) if lasting
      emit "#{field(me, name)} = #{coerce(v, opt(t), node).code}"
      lasting_set(me, name) if lasting && lasting?(c, name)
      v
    end

    def on_instance_variable_read_node(n)
      return get_field(@fn.me, n.name) if @fn.kind == :object
      nope("#{n.name} of #{@fn.mod}: what a class or module keeps between requests", n) if @fn.kind == :module
      super
    end
    def on_instance_variable_write_node(n)
      if @fn.kind == :object
        v = settle(expr(n.value))
        return set_field(@fn.me, n.name, v, n)
      end
      nope("#{n.name} of #{@fn.mod}: what a class or module keeps between requests", n) if @fn.kind == :module
      r = super
      emit "#{ivar(:"#{n.name}_set")} = .Some(true)" if @types[[:ivar, asks_ivar(:"#{n.name}_set"), :"#{n.name}_set"]]
      r
    end
    # Whether what a module keeps can be known again at the next start. A pool of threads (or what waits on
    # one) is another thing in every process, with counts and clocks of its own inside: nothing could hold the app to it.
    def same_at_start?(x, depth = 0, seen = {}.compare_by_identity)
      return true if depth > 8 || seen[x]
      seen[x] = true
      case x
      when String, Symbol, Numeric, true, false, nil, Module, Regexp, Proc then true
      when Array then x.all? { same_at_start?(_1, depth + 1, seen) }
      when Hash then x.all? { |k, v| same_at_start?(k, depth + 1, seen) && same_at_start?(v, depth + 1, seen) }
      else
        name = x.class.name.to_s
        return false if name.start_with?("Concurrent::") && name.match?(/Executor|ThreadPool|TimerTask|Promise|Future|Semaphore|Latch|Event|Agent|Actor/)
        x.instance_variables.all? { same_at_start?(x.instance_variable_get(_1), depth + 1, seen) }
      end
    end
    # `@x ||= ...`. In an object it is the object's. In a module or class it would outlive the request: that is only
    # the same as Ruby when the value cannot differ from one request to the next, and then it is simply worked out.
    def on_instance_variable_or_write_node(n)
      if @fn.kind == :object
        now = get_field(@fn.me, n.name)
        learn([:ivar, @fn.me.type[1], n.name], nil)
        code, = lines { @fn.depth += 1; set_field(@fn.me, n.name, settle(expr(n.value)), n); @fn.depth -= 1 }
        emit "if !(#{truth(now)}) {"
        @fn.lines.concat(code)
        emit "}"
        return get_field(@fn.me, n.name)
      end
      if @fn.kind == :module
        m = @fn.mod
        # Set when the app started (a configuration, say): taken as it is, and it must be the same where the app is served.
        if m.instance_variable_defined?(n.name) && !(now = m.instance_variable_get(n.name)).nil? && same_at_start?(now) && (v = (from_ruby(now) rescue nil))
          # It may also have been worked out just now, by something the compiler asked: the method that does is asked again.
          by = @fn.def_node.name.to_s if @fn.def_node.respond_to?(:name) && @fn.def_node.parameters.nil? && m.respond_to?(@fn.def_node.name, true)
          facts.same(["state", m.name, n.name.to_s, *by], "#{n.name} of #{m.name}")
          return v
        end
        why = unsteady(n.value, m)
        nope("#{n.name} of #{m} is kept between requests, and #{why}", n) if why
        # It cannot differ between requests, so Ruby may work it out now, and again at the start.
        name = @fn.def_node.respond_to?(:name) && @fn.def_node.name
        if name && (@fn.def_node.parameters.nil?) && m.respond_to?(name, true) && (now = (m.send(name) rescue nil)) && m.instance_variable_defined?(n.name) && same_at_start?(m.instance_variable_get(n.name)) && (v = (from_ruby(m.instance_variable_get(n.name)) rescue nil))
          facts.same(["state", m.name, n.name.to_s, name.to_s], "#{n.name} of #{m.name}")
          return v
        end
        return settle(expr(n.value))
      end
      # In a helper: what it works out once for a page, when that cannot differ from one request to the next, is
      # worked out by Ruby now and must be the same where the app is served.
      if @fn.kind == :view && @fn.def_node.respond_to?(:name) && @fn.def_node.parameters.nil? && @fn.mod.is_a?(Module) && !gathers?(n) && !unsteady(n.value, @fn.mod, [], true)
        v = helper_state(@fn.def_node.name, n.name) and return v
      end
      super
    end
    # `@items ||= []`: something to be filled while the page is made, not something worked out once. (gather.rb hands an
    # empty hash on as what makes one.)
    def gathers?(n) = n.value.is_a?(Thunk) || (n.value.is_a?(Prism::ArrayNode) && n.value.elements.empty?) || (n.value.is_a?(Prism::HashNode) && n.value.elements.empty?) || (n.value.is_a?(Prism::CallNode) && n.value.name == :new)
    def helper_view = (@helper_view ||= {})[@fn.raw_cls] ||= Object.const_get(@fn.raw_cls).helpers
    def helper_state(meth, ivar)
      h = helper_view
      (h.send(meth) rescue return nil)
      return nil unless h.instance_variable_defined?(ivar)
      v = (from_ruby(h.instance_variable_get(ivar)) rescue nil) or return nil
      facts.same(["helper", @fn.raw_cls, meth.to_s, ivar.to_s], "#{ivar} of the helper #{meth}")
      v
    end
    # A steady helper of one argument that only asks a steady hash of its own by that argument (`table[name]`,
    # `table.dig(name, 1)`): Ruby works it out now for every key of that hash. For anything else the method would fail
    # in Ruby or go another way, so then Rails answers.
    def tabled(d, arg, node)
      ps = d.node.parameters
      return nil unless @fn.kind == :view || %i[view].include?(@fn.kind)
      return nil unless ps && ps.requireds.size == 1 && ps.optionals.empty? && ps.keywords.empty? && !ps.rest && !ps.keyword_rest && !ps.block && d.node.body
      return nil unless %i[str sym].include?(bare(arg.type)) && arg.lit.nil? && d.owner.is_a?(Module)
      p = ps.requireds[0].name
      src = nil
      find = ->(x) do
        if x.is_a?(Prism::CallNode) && %i[[] dig fetch key?].include?(x.name) && x.receiver.is_a?(Prism::CallNode) && x.receiver.receiver.nil? && x.receiver.arguments.nil? &&
           (a = x.arguments&.arguments&.first).is_a?(Prism::LocalVariableReadNode) && a.name == p
          src ||= x.receiver.name
        end
        x.compact_child_nodes.each(&find)
      end
      find[d.node.body]
      return nil unless src && !unsteady(d.node.body, d.owner, [], true)
      key = [d.node, @fn.raw_cls]
      table = (@tables ||= {})[key] ||= begin
        h = Object.const_get(@fn.raw_cls).helpers
        dom = (h.send(src) rescue nil)
        next_table = dom.is_a?(Hash) && dom.size <= 2000 && dom.keys.all? { _1.is_a?(String) || _1.is_a?(Symbol) } ? (dom.keys.to_h { |k| [k, h.send(d.node.name, k)] } rescue nil) : nil
        next_table || :none
      end
      return nil if table == :none
      t = (from_ruby(table) rescue nil) or return nil
      facts.same(["helper_table", @fn.raw_cls, d.node.name.to_s, src.to_s], "what the helper #{d.node.name} gives")
      h = to_hash(t)
      arg = need(arg, d.node.name)
      at = hash_at(h, arg)
      emit "if #{at} < 0 { fail cx.rt.elsewhere(#{q("#{d.node.name} of something it was not worked out for")}) }"
      void?(h.type[2]) ? NIL : hold("#{hvals(h)}[#{at}.to_u64()]", h.type[2])
    end
    def call_def(d, me, args, node, kind:, mod:, cls: @fn.raw_cls, named: {}, blk: :from_call)
      if kind == :view && me.nil? && args.size == 1 && named.empty? && d.node.respond_to?(:name)
        r = tabled(d, settle(args[0]), node) and return r
      end
      super
    end
    # Why the value of this code may differ from one request to the next, or nil. It may read constants, the
    # environment and methods of its own module that are as steady themselves, and nothing of the request.
    UNSTEADY = %w[Time Date DateTime Random SecureRandom Current Thread Process File Dir IO Kernel]
    REQUEST = %i[request params session cookies flash response rand srand sleep binding gets system exec fork]
    def unsteady(node, mod, seen = [], inst = false)
      case node
      when Prism::InstanceVariableOrWriteNode
        # @x ||= v, of a helper: as steady as v is.
        return inst ? unsteady(node.value, mod, seen, inst) : "`#{node.slice[0, 30]}` is state of its own"
      when Prism::InstanceVariableReadNode, Prism::InstanceVariableWriteNode, Prism::ClassVariableReadNode, Prism::GlobalVariableReadNode, Prism::XStringNode
        return "`#{node.slice[0, 30]}` is state of its own"
      when Prism::ConstantReadNode, Prism::ConstantPathNode
        return "it uses #{node.slice}" if UNSTEADY.include?(node.slice.delete_prefix("::").split("::").first)
      when Prism::CallNode
        if node.receiver.nil? && !node.variable_call? || (node.receiver.nil? && !local?(node))
          return "it calls `#{node.name}`" if REQUEST.include?(node.name)
          unless %i[lambda proc raise format sprintf Integer Float String Array block_given? require].include?(node.name)
            d = @app.find_def(mod, node.name, singleton: !inst) or return "it calls `#{node.name}`, which is not the module's own"
            return "it calls `#{node.name}`, which is another module's" if inst && !d.owner.equal?(mod)
            unless seen.include?(d.node)
              seen << d.node
              why = d.node.body && unsteady(d.node.body, mod, seen, inst)
              return why if why
            end
          end
        end
      end
      node.compact_child_nodes.each { |c| why = unsteady(c, mod, seen, inst) and return why }
      nil
    end
    def local?(node) = node.is_a?(Prism::CallNode) && node.variable_call? && false

    # defined?(@x): an instance variable that was given nil is defined too, so each such variable has a mark of its own.
    def on_defined_node(n)
      x = n.value
      x = x.body.body[0] if x.is_a?(Prism::ParenthesesNode) && x.body&.body&.size == 1
      if x.is_a?(Prism::InstanceVariableReadNode)
        if @fn.kind == :object
          nope("defined?(#{x.name}) of an object", n)
        elsif @fn.kind != :module
          learn([:ivar, asks_ivar(:"#{x.name}_set"), :"#{x.name}_set"], :bool)
          return V.new("(#{ivar(:"#{x.name}_set")} ?? false)", :bool)
        end
      end
      if x.is_a?(Prism::ConstantReadNode) || x.is_a?(Prism::ConstantPathNode)
        k = @app.const(x.slice.delete_prefix("::"), x.slice.start_with?("::") ? nil : @fn.mod)
        return from_ruby(k.is_a?(Module) ? "constant" : nil) if k.nil? || k.is_a?(Module)
      end
      return from_ruby(@fn.vars.key?(x.name) ? "local-variable" : nil) if x.is_a?(Prism::LocalVariableReadNode)
      nope("defined?(#{x.slice[0, 40]})", n)
    end

    # ---------- making ----------

    def class_call(me, n, args, used)
      k = me.type[1]
      # A class of a gem, made by that gem's own code (a helper of the gem that builds an object of the gem).
      mine = k.is_a?(Class) && (app_class?(k) || (app_class?(k, true) && (g = Object.const_source_location(App.name_of(k))&.first.to_s[%r{\A.*/gems/[^/]+/}]) && (@fn.file.to_s.start_with?("/") ? @fn.file.to_s : @app.path(@fn.file.to_s)).start_with?(g)))
      if mine
        case n.name
        when :new, :[] then return make(k, n, args) if n.name == :new || data?(k) || struct?(k)
        when :members then return from_ruby(k.members) if data?(k) || struct?(k)
        when :name, :to_s then return from_ruby(k.name) if args.empty?
        when :=== then return is_a(expr(args[0]), k, n) if args.size == 1
        end
      end
      if n.name == :new && k.is_a?(Class) && k < Exception && !@app.framework?(Object.const_source_location(k.name)&.first.to_s)
        vals, = arguments(args)
        msg = vals[0] ? settle(vals[0]) : from_ruby(k.name)
        return V.new(nil, :exception, [k, msg])
      end
      if k == Array && n.name == :wrap && args.size == 1
        v = settle(expr(args[0]))
        return list_of([]) if v.type == :nil
        return v if v.type.is_a?(Array) && v.type[0] == :arr
        # One that may be nil: the thing in a list, or a list of nothing.
        if opt?(v.type) && !any?(v.type[1]) && !(v.type[1].is_a?(Array) && %i[arr tup hash set].include?(v.type[1][0]))
          out = new_list(v.type[1])
          some(held(v)) { |x| emit "#{slot(arrays(v.type[1]), out)}.push(#{x.code})" }
          return out
        end
        # One of several kinds: a list is itself, nil is none, anything else a list of it.
        if any?(v.type)
          return fan(held(v)) do |x|
            next list_of([]) if x.type == :nil
            next x if arr?(x.type)
            nope("Array.wrap of #{show(x.type)}", n) if x.type.is_a?(Array) && %i[hash tup set].include?(x.type[0])
            list_of([x])
          end
        end
        nope("Array.wrap of #{show(v.type)}", n) if opt?(v.type)
        return list_of([v])
      end
      # The empty ones of Ruby's own classes.
      if n.name == :new && args.empty? && !n.block
        return V.new(nil, :options, {}) if k == Hash
        return list_of([]) if k == Array
        return from_ruby("") if k == String
      end
      return list_call(expr(args[0]), Hashes::Rewritten.new(n, [], nil, :uniq), [], used) if defined?(Set) && k == Set && n.name == :new && args.size == 1 && !n.block
      case n.name
      when :name, :to_s then return from_ruby(App.name_of(k)) if args.empty? && App.name_of(k)
      when :=== then return kind_test(expr(args[0]), k, n) if args.size == 1
      when :==, :equal?, :eql? then (o = expr(args[0]); return from_ruby(o.type.is_a?(Array) && o.type[0] == :class && o.type[1].equal?(k))) if args.size == 1
      when :!= then (o = expr(args[0]); return from_ruby(!(o.type.is_a?(Array) && o.type[0] == :class && o.type[1].equal?(k)))) if args.size == 1
      when :<, :<= then (o = expr(args[0]); return from_ruby(!!k.send(n.name, o.type[1])) if o.type.is_a?(Array) && o.type[0] == :class) if args.size == 1
      end
      r = super
      return r if r
      # A method the module has by `module_function`, or from a module it extends.
      if k.is_a?(Module) && k.respond_to?(n.name) && (d = @app.find_def(k, n.name, singleton: true))
        vals, named = arguments(args)
        return call_def(d, nil, vals, n, kind: :module, mod: k, named:)
      end
      nil
    end

    def make(k, n, args)
      c = App.name_of(k)
      vals, named = arguments(args)
      r = fresh(c)
      if (data?(k) || struct?(k)) && (d = @app.find_def(k, :initialize))
        # Its own initialize, which hands on to Data's or Struct's with `super`.
        call_def(d, r, vals, n, kind: :object, mod: d.owner, cls: c, named:)
        emit "#{opool(c)}[#{r.code}.to_u64()].fz = true" if data?(k)
        return r
      end
      if data?(k) || struct?(k)
        ms = k.members
        if named.any? && vals.empty? && (data?(k) || k.keyword_init? != false)
          (named.keys - ms).each { nope("unknown keyword: :#{_1} for #{c}", n) }
          nope("missing keyword: :#{(ms - named.keys).first} for #{c}", n) if data?(k) && (ms - named.keys).any?
          ms.each { |m| set_field(r, :"@#{m}", named[m] || NIL, n, init: true) }
        else
          vals << V.new(nil, :options, named) if named.any?
          nope("wrong number of arguments for #{c}.new (given #{vals.size}, expected #{ms.size})", n) if vals.size > ms.size || (data?(k) && vals.size < ms.size)
          ms.each_with_index { |m, i| set_field(r, :"@#{m}", vals[i] || NIL, n, init: true) }
        end
        emit "#{opool(c)}[#{r.code}.to_u64()].fz = true" if data?(k)
        return r
      end
      if (d = @app.find_def(k, :initialize))
        call_def(d, r, vals, n, kind: :object, mod: d.owner, cls: c, named:)
      elsif vals.any? || named.any? then nope("wrong number of arguments for #{c}.new (given #{vals.size}, expected 0)", n) end
      r
    end
    # ---------- calls ----------

    # Inside an object a bare name may be one of its own methods.
    def free_call(n, args, used)
      return @fn.vars[n.name] if args.empty? && n.receiver.nil? && @fn.vars.key?(n.name)
      # What `class_attribute` gave the controller: set while the class was read, so known.
      if %i[controller view].include?(@fn.kind) && args.empty? && n.receiver.nil? && (note(:cattr, n.name); k = Object.const_get(@fn.raw_cls)).respond_to?(n.name) && k.method_defined?(n.name) &&
         class_attribute?(k, n.name) && (v = from_ruby(k.public_send(n.name)))
        return v
      end
      if @fn.kind == :object && @fn.me && inst?(@fn.me.type)
        r = inst_call(@fn.me, n, args, used) and return r
      end
      # A bare `new` in a class's own class method: the class making one of its own, a gem's class by the gem's code too.
      return make(@fn.mod, n, args) if @fn.kind == :module && n.name == :new && n.receiver.nil? && @fn.mod.is_a?(Class) && (app_class?(@fn.mod) || app_class?(@fn.mod, true))
      super
    end

    # `def post_path(post, **options) = super(post, "from" => "app", **options)`: what stands above a method of a route's
    # name is the route's own helper.
    def route_named_like? = %i[view controller].include?(@fn.kind) && @fn.def_node.respond_to?(:name) && @fn.def_node.name.to_s.match?(/\A\w+_(?:path|url)\z/) && @app.routes.any? { _1.name == @fn.def_node.name.to_s[/\A(\w+)_/, 1] }
    def route_above(n, args) = route_call(@fn.def_node.name.to_s, args) || nope("super here", n)
    # All a method was given, as `super` alone hands it on.
    def handed_on(ps, n)
      out = ((ps&.requireds || []) + (ps&.optionals || [])).map { |p| given(@fn.vars[p.name] || NIL, n) }
      if ps&.rest.is_a?(Prism::RestParameterNode)
        l = ps.rest.name ? @fn.vars[ps.rest.name] : list_of(@fn_rest || [])
        nope("super with a list of unknown length", n) unless l && ((l.parts && l.parts[0] == :list) || l.type == [:arr, :nil])
        out.concat((l.parts ? l.parts[1] : []).map { given(_1, n) })
      end
      named = (ps&.keywords || []).to_h { |p| [p.name, @fn.vars[p.name] || NIL] }
      if ps&.keyword_rest.is_a?(Prism::KeywordRestParameterNode)
        more = @fn.vars[ps.keyword_rest.name || :"**"]
        nope("super with names that are worked out", n) unless more&.type == :options
        named.merge!(more.lit)
      end
      named.any? ? out << given(V.new(nil, :options, named), n) : out
    end
    # `super`: the same method of the next class or module up. With no arguments of its own it hands on those it was given.
    def on_super_node(n) = up(n, n.arguments&.arguments || [], n.block)
    def on_forwarding_super_node(n)
      ps = @fn.def_node.respond_to?(:parameters) ? @fn.def_node.parameters : nil
      return route_above(n, handed_on(ps, n)) if route_named_like?
      nope("super in a method with these parameters", n) if ps && (ps.rest || ps.posts.any? || (ps.keyword_rest && !(ps.keyword_rest.is_a?(Prism::KeywordRestParameterNode) && @fn.vars[ps.keyword_rest.name || :"**"]&.type == :options)))
      pos = ((ps&.requireds || []) + (ps&.optionals || [])).map { |p| given(@fn.vars[p.name] || NIL, n) }
      keys = (ps&.keywords || []).to_h { |p| [p.name, @fn.vars[p.name] || NIL] }
      # What came by other names goes on as it came.
      keys = keys.merge(@fn.vars[ps.keyword_rest.name || :"**"].lit) if ps&.keyword_rest
      up(n, pos, n.block, keys)
    end
    def up(n, args, block, keys = nil)
      name = @fn.def_node&.respond_to?(:name) ? @fn.def_node.name : nope("super here", n)
      return route_above(n, args) if route_named_like?
      nope("super here", n) unless @fn.kind == :object && @fn.me
      k = klass(@fn.me.type)
      above = k.ancestors.drop_while { !_1.equal?(@fn.mod) }.drop(1)
      owner = above.find { |a| a.instance_methods(false).include?(name) || a.private_instance_methods(false).include?(name) }
      vals, named = arguments(args)
      named = keys.merge(named) if keys
      if owner && (d = @app.find_def(owner, name)) && d.owner.equal?(owner)
        blk = block ? blk_of(block) : (@fn.blk.is_a?(Blk) ? @fn.blk : nil)
        return call_def(d, @fn.me, vals, n, kind: :object, mod: owner, cls: @fn.me.type[1], named:, blk:)
      end
      # What Data and Struct do themselves when an object is made.
      if name == :initialize && (data?(k) || struct?(k)) && (owner.nil? || owner == Data || owner == Struct || owner == k.superclass)
        ms = k.members
        named = ms.zip(vals).to_h.compact.merge(named) if vals.any?
        (named.keys - ms).each { nope("unknown keyword: :#{_1} for #{k}", n) }
        ms.each { |m| set_field(@fn.me, :"@#{m}", named[m] || NIL, n, init: true) }
        return NIL
      end
      # A module laid over a Data or a Struct whose method asks for the member itself.
      return get_field(@fn.me, :"@#{name}") if (data?(k) || struct?(k)) && k.members.include?(name) && owner.is_a?(Class) && k <= owner && vals.empty? && named.empty?
      return NIL if name == :initialize && (owner.nil? || owner == BasicObject || owner == Object) && vals.empty? && named.empty?
      nope("super, which is #{owner || "nothing"}##{name} here", n)
    end
    # An object in a text is what its own to_s gives. That is worked out before the text is begun: a text in the
    # making must not have another made in the middle of it.
    def own_text(p)
      d = @app.find_def(klass(p.type), :to_s) or nope("#{p.type[1]} inside a text: it has no to_s of its own")
      r = settle(call_def(d, p, [], d.node, kind: :object, mod: d.owner, cls: p.type[1], blk: nil))
      %i[str safe sym].include?(r.type) ? r : nope("a to_s that gives #{show(r.type)}")
    end
    def wordy?(t) = inst?(t) || (opt?(t) && wordy?(t[1])) || (any?(t) && kinds_of(t).any? { wordy?(_1) })
    def worded(p)
      return p unless p.is_a?(V) && !p.parts && wordy?(p.type)
      return own_text(p) if inst?(p.type)
      return safe_block(settle(p)) { |x| worded(x) } if opt?(p.type)
      fan(p) { |x| x.type == :nil ? from_ruby("") : settle(V.new(nil, :str, nil, [worded(x)])) }
    end
    def settle(v)
      x = v.parts && v.parts[0] == :list && @of_const[v]
      return kept(v, x) if x && x.size > 24 && !unkept?(v) && v.type[1] != :nil
      if v.parts && v.parts[0] != :list && v.type != :range && v.parts.any? { _1.is_a?(V) && !_1.parts && wordy?(_1.type) }
        v = V.new(v.code, v.type, v.lit, v.parts.map { worded(_1) })
      end
      super
    end
    def write(v)
      return super unless v.is_a?(V) && !v.parts && wordy?(v.type)
      write(worded(v))
    end

    # Whether a method of the class is the reader `class_attribute` made: Ruby names the line that says class_attribute.
    def class_attribute?(k, name)
      file, line = k.instance_method(name).source_location
      return false unless file
      return true if file.match?(%r{active_support/(core_ext/class/attribute|class_attribute)\.rb\z})
      return false unless Bor.there?(file) && !@app.framework?(file)
      text = ((@src_lines ||= {})[file] ||= Bor.lines_of(file))[line - 1].to_s
      text.match?(/\bclass_attribute\b/) && text.match?(/:#{Regexp.escape(name.to_s)}\b/)
    end
    def attr_of(k, name)
      m = k.instance_method(name) rescue (return nil)
      file, line = m.source_location
      return nil unless file && !@app.framework?(file) && Bor.there?(file)
      src = (@src_lines ||= {})[file] ||= Bor.lines_of(file)
      text = src[line - 1].to_s
      base = name.to_s.chomp("=")
      # attr_reader(*FIELDS): the names are in a constant.
      listed = -> { text.scan(/\*\s*([A-Z]\w*(?:::[A-Z]\w*)*)/).flatten.any? { |c| Array(m.owner.const_get(c)).any? { _1.to_s == base } rescue false } }
      return nil unless text.match?(/\battr(_reader|_writer|_accessor)?\b/) && (text.match?(/[:"']#{Regexp.escape(base)}\b/) || listed.())
      name.end_with?("=") ? [:set, :"@#{base}"] : [:get, :"@#{base}"]
    end

    def inst_call(me, n, args, used)
      c = me.type[1]
      k = klass(me.type)
      name = n.name
      me = hold(me.code, me.type) unless me.code.match?(/\A\w+\z/)
      if (d = @app.find_def(k, name))
        vals, named = arguments(args)
        return call_def(d, me, vals, n, kind: :object, mod: d.owner, cls: c, named:)
      end
      ms = members(k)
      return get_field(me, :"@#{name}") if ms.include?(name) && args.empty?
      if struct?(k) && name.end_with?("=") && ms.include?(name.to_s.chomp("=").to_sym) && args.size == 1
        return set_field(me, :"@#{name.to_s.chomp("=")}", expr(args[0]), n)
      end
      if (a = attr_of(k, name))
        return get_field(me, a[1]) if a[0] == :get && args.empty?
        return set_field(me, a[1], expr(args[0]), n) if a[0] == :set && args.size == 1
      end
      case name
      when :to_h
        return V.new(nil, :options, ms.to_h { |m| [m, get_field(me, :"@#{m}")] }) if ms.any? && args.empty? && !n.block
      when :with
        if data?(k)
          _, named = arguments(args)
          (named.keys - ms).each { nope("unknown keyword: :#{_1} for #{c}", n) }
          r = fresh(c)
          ms.each { |m| set_field(r, :"@#{m}", named[m] || get_field(me, :"@#{m}"), n, init: true) }
          emit "#{opool(c)}[#{r.code}.to_u64()].fz = true"
          return r
        end
      when :dup, :clone
        r = fresh(c)
        emit "#{opool(c)}[#{r.code}.to_u64()] = #{opool(c)}[#{me.code}.to_u64()]"
        emit "#{opool(c)}[#{r.code}.to_u64()].fz = #{name == :clone ? "#{opool(c)}[#{me.code}.to_u64()].fz" : data?(k).to_s}"
        return r
      when :freeze then emit "#{opool(c)}[#{me.code}.to_u64()].fz = true"; return me
      when :frozen? then return V.new("#{opool(c)}[#{me.code}.to_u64()].fz", :bool)
      when :equal? then (o = settle(expr(args[0])); return o.type == me.type ? V.new("(#{me.code} == #{o.code})", :bool) : opt?(o.type) && o.type[1] == me.type ? V.new("(#{o.code} == .Some(#{me.code}))", :bool) : from_ruby(false)) if args.size == 1
      when :eql? then return equal(me, settle(expr(args[0])), false) if args.size == 1
      when :instance_variable_get then (s = expr(args[0]).lit; return ms.any? ? NIL : get_field(me, s.to_sym) if s) if args.size == 1
      when :hash then nope("the hash of an object", n)
      end
      nil
    end

    def identity?(k) = !data?(k) && !struct?(k)
    # Two objects are the same one, or for a Data or Struct, of the same values.
    def same(a, b, t)
      return super unless inst?(t)
      k = klass(t)
      return "(#{a} == #{b})" if identity?(k)
      "#{eq_fn(t[1])}(mut cx, #{a}, #{b})?"
    end
    def eq_fn(c)
      name = "o_eq_#{flat(c)}"
      key = [:model, name]
      return name if @fns.key?(key)
      t = [:inst, c]
      function(key, name, args: { a: t, b: t }, file: @app.rel(Object.const_source_location(c)[0]), mod: klass(t), kind: :module) do
        emit "if v_a == v_b { return true }"
        members(klass(t)).each { |m| emit "if !(#{equal(get_field(V.new("v_a", t), :"@#{m}"), get_field(V.new("v_b", t), :"@#{m}"), false).code}) { return false }" }
        learn([:ret, key], :bool)
        V.new("true", :bool)
      end
      name
    end
    def equal(a, b, no)
      if [a, b].any? { _1.type.is_a?(Array) && _1.type[0] == :class }
        return from_ruby(([a, b].all? { _1.type.is_a?(Array) && _1.type[0] == :class } && a.type[1].equal?(b.type[1])) != no)
      end
      t = [a, b].map { bare(_1.type) }.find { inst?(_1) }
      if t && (d = @app.find_def(klass(t), :==)) && inst?(bare(a.type)) && !opt?(a.type)
        r = call_def(d, a, [b], d.node, kind: :object, mod: d.owner, cls: a.type[1], blk: nil)
        return V.new(no ? "!(#{truth(r)})" : truth(r), :bool)
      end
      if t && !identity?(klass(t)) && [a, b].all? { _1.type == t }
        a, b = [a, b].map { _1.code.match?(/\A\w+\z/) ? _1 : hold(_1.code, _1.type) }
        r = hold(same(a.code, b.code, t), :bool)
        return V.new(no ? "!#{r.code}" : r.code, :bool)
      end
      super
    end

    # Whether a value is of a class, where the compiler can tell; a value of several kinds is asked when the program runs.
    def is_a(v, k, n)
      t = v.type
      return from_ruby(k == NilClass || k == Object || k == BasicObject) if t == :nil
      if opt?(t)
        inner = is_a(V.new("x", t[1]), k, n)
        return V.new("(match #{settle(v).code} { .Some(x) => #{inner.code}, .None => #{k == NilClass || k == Object} })", :bool) unless inner.lit.nil? && false
      end
      r = ruby_kind(t) or nope("is_a?(#{k}) of #{show(t)}", n)
      from_ruby(r.any? { _1 <= k })
    end
    # The Ruby classes a value of this type may be.
    def ruby_kind(t)
      case t
      when :str, :safe then [String]
      when :sym then [Symbol]
      when :int then [Integer]
      when :float then [Float]
      when :bool then nil
      when :nil then [NilClass]
      when :time then [Time]
      when :date then [Date]
      when :range then [Range]
      when :regex then [Regexp]
      when :proc then [Proc]
      when :options then [Hash]
      when Array
        case t[0]
        when :arr then [Array]
        when :hash then [Hash]
        when :inst, :obj then [klass(t)]
        when :enum then [String]
        end
      end
    end

    # ---------- constants ----------

    # A template is not written inside the controller or its helpers: a bare constant in it is one of the top level, or
    # Ruby finds none (NameError). So it is not looked for in the controller here either; Rails answers such a page.
    def on_constant_read_node(n)
      return super unless @fn.kind == :view && @fn.file.to_s.match?(/\.(erb|jbuilder|builder)\z/) && @fn.prefix == ""
      x = @app.const(n.name.to_s, nil)
      nope("the constant #{n.name}, which a page does not see by its bare name", n) if x.nil? && !Object.const_defined?(n.name)
      was, @fn.mod = @fn.mod, Object
      begin
        super
      ensure
        @fn.mod = was
      end
    end

    # A large hash or list that was there when the app started is written out once, with the constants, and not again
    # each time it is asked.
    # Wanted as a hash of wider things than it holds, it is made once more, as that.
    def kept(v, x, t = nil)
      own = real_type(v)
      x = (@kept_as ||= {})[[x.object_id, t]] ||= [x, t] if t && t != own
      return @kept[x][0] if @kept.key?(x)
      name = "k_#{@kept.size}"
      @kept[x] = [V.new("cx.#{name}", t || own), v, name]
      @kept[x][0]
    end
    def from_ruby(x)
      if x.is_a?(Hash) || x.is_a?(Array)
        v = super
        @of_const[v] = x if v && @of_const
        return v
      end
      return V.new(nil, :proc, Blk.new(*proc_node(x).then { |node, file| [node, { vars: {}, me: nil, cls: nil, mod: x.binding.receiver.is_a?(Module) ? x.binding.receiver : Object, kind: :module, file:, prefix: "k_", ret: nil, blk: nil }] }, nil, x.lambda?, nil)) if x.is_a?(Proc) && plain_proc?(x)
      return list_of(x.map { from_ruby(_1) || (return nil) }, x.to_a) if defined?(Set) && x.is_a?(Set)
      return V.new((x - Date.new(1970, 1, 1)).to_i.to_s, :date) if x.instance_of?(Date)
      return V.new(((x.to_r * 1_000_000).to_i).to_s, :time) if x.instance_of?(Time) && x.utc?
      return super unless x.class.is_a?(Class) && !x.is_a?(Module) && app_class?(x.class, true)
      const_obj(x)
    end
    # The source of a lambda. Two on one line are told apart by where Ruby says each begins.
    def proc_node(x)
      file, line = x.source_location
      list = @app.nodes(file)[[:lambda, line]] || []
      if list.size > 1 && defined?(RubyVM::InstructionSequence) && (at = (RubyVM::InstructionSequence.of(x).to_a[4][:code_location] rescue nil))
        hit = list.select { |nd| l = nd.location; (l.start_line < at[0] || (l.start_line == at[0] && l.start_column <= at[1])) && (l.end_line > at[2] || (l.end_line == at[2] && l.end_column >= at[3])) }
        hit = hit.min_by { |nd| nd.location.length }
        return [hit, @app.rel(file)] if hit
        nope("two blocks on one line that cannot be told apart (#{@app.rel(file)}:#{line})")
      end
      @app.lambda_node(x)
    end
    def plain_proc?(p)
      f, = p.source_location
      f && !@app.framework?(f) && Bor.there?(f) && p.binding.local_variables.empty?
    rescue ArgumentError
      false
    end
    # An object a constant holds: a row at the bottom of its class's pool, written once at the start.
    def const_obj(x)
      return @known[x] if @known.key?(x)
      c = x.class.name
      rows = @rows[c] ||= []
      v = @known[x] = V.new("#{rows.size}u32", [:inst, c], x)
      rows << (row = { fz: x.frozen? })
      opool(c)
      vals = members(x.class).any? ? x.to_h.transform_keys { :"@#{_1}" } : x.instance_variables.to_h { [_1, x.instance_variable_get(_1)] }
      vals.each do |name, val|
        # What cannot be held (a logger, a class with state of its own) is left out: asking for it is refused then.
        f = lock?(val) ? V.new("0", :held_lock) : (packed(val) || from_ruby(val) rescue nil)
        if f.nil? || unkept?(f) then (@unheld ||= {})[[c, name]] = true; next end
        learn([:ivar, c, name], bare(real_type(f))) unless f.type == :nil
        # A list, hash, set or object not frozen may be changed in place while serving: it lasts from its first use.
        (@thawed ||= {})[[c, name]] = true if thawed?(val)
        row[name] = f
      end
      v
    end
    def thawed?(x) = !x.frozen? && !lock?(x) && (x.is_a?(Hash) || x.is_a?(Array) || (defined?(Set) && x.is_a?(Set)) || (x.class.is_a?(Class) && app_class?(x.class, true)))
    # What only the compiler can hold has no place in a row: a lambda, a pattern, or a list or hash with one in it.
    def unkept?(f)
      return f.parts[1].any? { unkept?(_1) } if f.parts && f.parts[0] == :list
      return f.lit.values.any? { unkept?(_1) } if f.type == :options && f.lit.is_a?(Hash)
      static?(f)
    end
    # The function that makes the constants' objects, and counts what has to stay.
    def consts_fn
      return if @rows.empty? && @kept.empty? && @fns.none? { |k, _| k == [:consts] }
      function([:consts], "consts", file: "constants", kind: :module, mod: Object) do
        @rows.each do |c, rows|
          emit "#{opool(c)}.truncate(0)"
          emit "for _ in 0..#{rows.size} { let _ = o_new_#{flat(c)}(mut cx) }"
        end
        done = 0
        # Filling one may name another, which then is a row too.
        while (todo = @rows.sum { _2.size }) > done
          @rows.each do |c, rows|
            rows.each_with_index do |row, i|
              next if row[:done]
              row[:done] = true
              done += 1
              me = V.new("#{i}u32", [:inst, c])
              row.each { |name, v| next if %i[done fz].include?(name); t = @types[[:ivar, c, name]] or next; emit "#{field(me, name)} = #{coerce(settle(v), opt(t)).code}" }
              # Frozen where the object is; one that is not may be changed while serving, which kept.rb keeps.
              emit "#{opool(c)}[#{i}].fz = #{row[:fz] ? "true" : "false"}"
            end
          end
          nope("constants that make each other without end") if done > 100_000
          _ = todo
        end
        lasting_image
        # The large hashes and lists, each once. Making one may ask for another, so the list is gone through until it ends.
        made = 0
        while made < @kept.size
          as, v, name = @kept.values[made]
          made += 1
          was = @kept
          r = begin
            @of_const = {}.compare_by_identity.merge(@of_const.reject { |k, _| k.equal?(v) })
            v.type == :options ? to_hash(V.new(v.code, v.type, v.lit, v.parts), as.type) : settle(V.new(v.code, v.type, v.lit, v.parts))
          end
          emit "cx.#{name} = #{r.code}"
        end
        learn([:ret, [:consts]], [:opt, :int])
        NIL
      end
    end

    # What the program keeps besides what build.rb knows of: pools of objects, tuples and hashes. Each pool is cut back
    # after a request to where it stood when the constants had been made.
    def state
      fields, fresh, reset, defs = [], [], [], []
      @insts.each_key do |c|
        fs = fields(c)
        defs << "@derive(Copy) pub struct O_#{flat(c)} { fz: bool = false#{fs.map { |f| ", f_#{member_name(f)}: #{blood(opt(@types[[:ivar, c, f]]))} = #{zero(opt(@types[[:ivar, c, f]]))}" }.join} }"
        defs << "fn o_new_#{flat(c)}(mut cx: Cx) -> u32 { cx.o_#{flat(c).underscore}.push(O_#{flat(c)} {})\n(cx.o_#{flat(c).underscore}.len() - 1).to_u32() }"
        fields << "o_#{flat(c).underscore}: Vec<O_#{flat(c)}>"
        fresh << "o_#{flat(c).underscore}: []"
      end
      @pools.each { |name, t| fields << "#{name}: Vec<#{t}>"; fresh << "#{name}: []" }
      @kept.each_value { |_, _, name| fields << "#{name}: u32"; fresh << "#{name}: 0" }
      defs << "@derive(Copy) pub enum Any { N#{@kinds.map { |t, i| ", K#{i}(#{blood(t)})" }.join} }" if @kinds&.any?
      defs << TEXT_CMP
      defs << RX_GROUP << RX_CHARS if @uses_rx
      [fields, fresh, reset, defs]
    end
    RX_GROUP = <<~BLOOD
      fn rx_group(mut cx: Cx, m: u32, i: u64) -> Option<rt.S> {
      let n = cx.a_i64[m.to_u64()].len()
      if 2 * i + 2 >= n { return .None }
      let from = cx.a_i64[m.to_u64()][2 * i]
      let to = cx.a_i64[m.to_u64()][2 * i + 1]
      if from < 0 { return .None }
      let s = rt.S { v: cx.a_i64[m.to_u64()][n - 1].to_u64() }
      .Some(rt.S.at(s.from() + from.to_u64(), (to - from).to_u64()))
      }
    BLOOD
    RX_CHARS = <<~BLOOD
      fn rx_chars(mut cx: Cx, m: u32, i: u64) -> i64 {
      let n = cx.a_i64[m.to_u64()].len()
      let s = rt.S { v: cx.a_i64[m.to_u64()][n - 1].to_u64() }
      cx.rt.chars(rt.S.at(s.from(), cx.a_i64[m.to_u64()][i].to_u64()))
      }
    BLOOD
    TEXT_CMP = <<~BLOOD
      fn text_cmp(mut cx: Cx, a: rt.S, b: rt.S) -> i64 {
      let n = std.num.min(a.len(), b.len())
      for i in 0..n {
      let x = cx.rt.text.byte(a.from() + i)
      let y = cx.rt.text.byte(b.from() + i)
      if x < y { return 0 - 1 }
      if x > y { return 1 }
      }
      if a.len() < b.len() { 0 - 1 } else if a.len() > b.len() { 1 } else { 0 }
      }
    BLOOD
    # Rewrites the resets build.rb wrote, so that what the constants made is kept.
    def keeping(fields, fresh, reset)
      mine = @fns.key?([:consts])
      names = fields.filter_map { _1[/\A((?:a|o|t|h)_\w+): Vec</, 1] }
      fields << "kept: Vec<u64>" << "made: bool"
      fresh << "kept: [#{names.map { "0u64" }.join(", ")}]" << "made: false"
      reset.reject! { |l| names.any? { |nm| l == "cx.#{nm}.truncate(0)" } }
      names.each_with_index { |nm, i| reset << "cx.#{nm}.truncate(cx.kept[#{i}])" }
      return unless mine
      reset << "if !cx.made {\ncx.made = true\nlet ok = try { let _ = consts(mut cx)?\ntrue } catch { rt.Raise { .. } => false }\nif !ok { cx.facts.on = false }\ncx.rt.keep = cx.rt.text.len()\n#{names.each_with_index.map { |nm, i| "cx.kept[#{i}] = cx.#{nm}.len()" }.join("\n")}\n}"
    end
  end

  class Compiler
    prepend Objects
  end
end
