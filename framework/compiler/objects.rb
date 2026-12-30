module Bor
  # Objects of the app's own classes. An object is a number: its place in the pool of its class, where its instance
  # variables stand side by side, each with the type the compiler found for it. Pools are cut back when the answer is
  # sent, like the records'. Objects that constants hold are put at the bottom of the pools once, when the program
  # starts, and stay there; nothing may change them afterwards.
  module Objects
    NIL = V.new(".None", :nil)
    def run
      super do
        @rows, @known, @insts, @pools, @tups, @unions, @made_consts = {}, {}.compare_by_identity, {}, {}, {}, {}, {}
        yield
        consts_fn
      end
    end

    def app_class?(k)
      return false unless k.is_a?(Class) && k.name && !@app.model?(k)
      (@app_class ||= {}).fetch(k) do
        f = Object.const_source_location(k.name)&.first
        @app_class[k] = !!(f && File.exist?(f) && !f.include?("/gems/") && !f.start_with?(RbConfig::CONFIG["rubylibdir"]) && !@app.framework?(f) && !(k < Exception) && !(k < ActiveRecord::Base) && !(defined?(ActiveSupport::CurrentAttributes) && k < ActiveSupport::CurrentAttributes) &&
          !(defined?(ActionController::Metal) && k < ActionController::Metal) && !(defined?(ActiveJob::Base) && k < ActiveJob::Base) && !(defined?(ActionMailer::Base) && k < ActionMailer::Base))
      end
    end
    def data?(k) = defined?(Data) && k < Data
    def struct?(k) = k < Struct
    def members(k) = data?(k) || struct?(k) ? k.members : []
    def klass(t) = Object.const_get(t[1])
    def inst?(t) = t.is_a?(Array) && t[0] == :inst
    def opool(c) = (@insts[c] = true; "cx.o_#{flat(c).underscore}")
    def field(v, name) = "#{opool(v.type[1])}[#{v.code}.to_u64()].f_#{name.to_s.delete("@")}"
    def fields(c) = @types.keys.select { _1[0] == :ivar && _1[1] == c && @types[_1] }.map { _1[2] }.sort
    def blood(t) = inst?(t) || (t.is_a?(Array) && %i[tup hash].include?(t[0])) ? "u32" : t == :rails_env || t == :caught ? "rt.S" : super
    def show(t) = inst?(t) ? t[1] : super

    def fresh(c) = hold("o_new_#{flat(c)}(mut cx)", [:inst, c])
    def get_field(me, name)
      t = @types[[:ivar, me.type[1], name]] or return NIL
      V.new(field(me, name), opt(t))
    end
    # Only while an object is being made (`init`) may a Data or a constant's object take a value.
    def set_field(me, name, v, node = nil, init: false)
      v = settle(v)
      c = me.type[1]
      learn([:ivar, c, name], bare(v.type)) unless v.type == :nil
      t = @types[[:ivar, c, name]] or return v
      emit "if #{opool(c)}[#{me.code}.to_u64()].fz { fail cx.rt.raise(.Error, #{q("can't modify frozen #{c}")}) }" unless init
      emit "#{field(me, name)} = #{coerce(v, opt(t), node).code}"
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
      emit "#{ivar(:"#{n.name}_set")} = .Some(true)" if @types[[:ivar, @fn.cls, :"#{n.name}_set"]]
      r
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
        why = unsteady(n.value, @fn.mod)
        nope("#{n.name} of #{@fn.mod} is kept between requests, and #{why}", n) if why
        return settle(expr(n.value))
      end
      super
    end
    # Why the value of this code may differ from one request to the next, or nil. It may read constants, the
    # environment and methods of its own module that are as steady themselves, and nothing of the request.
    UNSTEADY = %w[Time Date DateTime Random SecureRandom Current Thread Process File Dir IO Kernel]
    REQUEST = %i[request params session cookies flash response rand srand sleep binding gets system exec fork]
    def unsteady(node, mod, seen = [])
      case node
      when Prism::InstanceVariableReadNode, Prism::InstanceVariableWriteNode, Prism::InstanceVariableOrWriteNode, Prism::ClassVariableReadNode, Prism::GlobalVariableReadNode, Prism::XStringNode
        return "`#{node.slice[0, 30]}` is state of its own"
      when Prism::ConstantReadNode, Prism::ConstantPathNode
        return "it uses #{node.slice}" if UNSTEADY.include?(node.slice.delete_prefix("::").split("::").first)
      when Prism::CallNode
        if node.receiver.nil? && !node.variable_call? || (node.receiver.nil? && !local?(node))
          return "it calls `#{node.name}`" if REQUEST.include?(node.name)
          unless %i[lambda proc raise format sprintf Integer Float String Array block_given? require].include?(node.name)
            d = @app.find_def(mod, node.name, singleton: true) or return "it calls `#{node.name}`, which is not the module's own"
            unless seen.include?(d.node)
              seen << d.node
              why = d.node.body && unsteady(d.node.body, mod, seen)
              return why if why
            end
          end
        end
      end
      node.compact_child_nodes.each { |c| why = unsteady(c, mod, seen) and return why }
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
          learn([:ivar, @fn.cls, :"#{x.name}_set"], :bool)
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
      if k.is_a?(Class) && app_class?(k)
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
      case n.name
      when :name, :to_s then return from_ruby(k.name) if args.empty? && k.name
      when :=== then return is_a(expr(args[0]), k, n) if args.size == 1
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
      c = k.name
      vals, named = arguments(args)
      r = fresh(c)
      if data?(k) || struct?(k)
        nope("#{c}.new, which has an initialize of its own", n) if @app.find_def(k, :initialize)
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
      if @fn.kind == :object && @fn.me && inst?(@fn.me.type)
        r = inst_call(@fn.me, n, args, used) and return r
        k = klass(@fn.me.type)
        if (d = @app.find_def(k, n.name, singleton: true)).nil? && k.singleton_class.method_defined?(n.name) == false then nil end
      end
      super
    end

    def attr_of(k, name)
      m = k.instance_method(name) rescue (return nil)
      file, line = m.source_location
      return nil unless file && !@app.framework?(file) && File.exist?(file)
      src = (@src_lines ||= {})[file] ||= File.readlines(file)
      text = src[line - 1].to_s
      base = name.to_s.chomp("=")
      return nil unless text.match?(/\battr(_reader|_writer|_accessor)?\b/) && text.match?(/[:"']#{Regexp.escape(base)}\b/)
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
      when :instance_variable_get then (s = expr(args[0]).lit; return get_field(me, s.to_sym) if s) if args.size == 1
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

    def from_ruby(x)
      return V.new(nil, :proc, Blk.new(*@app.lambda_node(x).then { |node, file| [node, { vars: {}, me: nil, cls: nil, mod: x.binding.receiver.is_a?(Module) ? x.binding.receiver : Object, kind: :module, file:, prefix: "k_", ret: nil, blk: nil }] }, nil, x.lambda?, nil)) if x.is_a?(Proc) && plain_proc?(x)
      return list_of(x.map { from_ruby(_1) || (return nil) }, x.to_a) if defined?(Set) && x.is_a?(Set)
      return super unless x.class.is_a?(Class) && !x.is_a?(Module) && app_class?(x.class)
      const_obj(x)
    end
    def plain_proc?(p)
      f, = p.source_location
      f && !@app.framework?(f) && File.exist?(f) && p.binding.local_variables.empty?
    rescue ArgumentError
      false
    end
    # An object a constant holds: a row at the bottom of its class's pool, written once at the start.
    def const_obj(x)
      return @known[x] if @known.key?(x)
      c = x.class.name
      rows = @rows[c] ||= []
      v = @known[x] = V.new("#{rows.size}u32", [:inst, c], x)
      rows << (row = {})
      opool(c)
      vals = members(x.class).any? ? x.to_h.transform_keys { :"@#{_1}" } : x.instance_variables.to_h { [_1, x.instance_variable_get(_1)] }
      vals.each do |name, val|
        f = from_ruby(val) or nope("the constant object of #{c}, whose #{name} is a #{val.class}")
        learn([:ivar, c, name], bare(f.type)) unless f.type == :nil
        row[name] = f
      end
      v
    end
    # The function that makes the constants' objects, and counts what has to stay.
    def consts_fn
      return if @rows.empty? && @fns.none? { |k, _| k == [:consts] }
      function([:consts], "consts", file: "constants", kind: :module, mod: Object) do
        @rows.each do |c, rows|
          emit "#{opool(c)}.truncate(0)"
          rows.each { emit "let _ = o_new_#{flat(c)}(mut cx)" }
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
              row.each { |name, v| next if name == :done; t = @types[[:ivar, c, name]] or next; emit "#{field(me, name)} = #{coerce(settle(v), opt(t)).code}" }
              emit "#{opool(c)}[#{i}].fz = true"
            end
          end
          nope("constants that make each other without end") if done > 100_000
          _ = todo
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
        defs << "@derive(Copy) pub struct O_#{flat(c)} { fz: bool = false#{fs.map { |f| ", f_#{f.to_s.delete("@")}: #{blood(opt(@types[[:ivar, c, f]]))} = .None" }.join} }"
        defs << "fn o_new_#{flat(c)}(mut cx: Cx) -> u32 { cx.o_#{flat(c).underscore}.push(O_#{flat(c)} {})\n(cx.o_#{flat(c).underscore}.len() - 1).to_u32() }"
        fields << "o_#{flat(c).underscore}: Vec<O_#{flat(c)}>"
        fresh << "o_#{flat(c).underscore}: []"
      end
      @pools.each { |name, t| fields << "#{name}: Vec<#{t}>"; fresh << "#{name}: []" }
      defs << "@derive(Copy) pub enum Any { N#{@kinds.map { |t, i| ", K#{i}(#{blood(t)})" }.join} }" if @kinds&.any?
      defs << TEXT_CMP
      defs << RX_GROUP if @uses_rx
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
