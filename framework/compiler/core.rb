require_relative "app"

module Bor
  # A compiled value. `code` is a Blood expression without effects, `type` what it holds, `lit` its value when the source
  # already says it (a symbol, a string, a hash of options), `parts` the pieces of a text that need not be joined yet.
  V = Struct.new(:code, :type, :lit, :parts)

  # Types: :int :float :bool :str :sym :time :nil, :safe (HTML that is escaped already), [:opt, T], [:arr, T], [:obj, "Post"],
  # [:rel, "Post"], and what Rails hands out (:params, [:attrs, names], [:errors, "Post"], :error, [:form, ...], :format, :json).
  module Types
    module_function
    def opt(t) = t == :nil || (t.is_a?(Array) && t[0] == :opt) ? t : [:opt, t]
    def opt?(t) = t.is_a?(Array) && t[0] == :opt
    def bare(t) = opt?(t) ? t[1] : t
    def join(a, b, at = nil)
      return b if a.nil? || a == :never
      return a if b.nil? || b == :never || a == b
      return opt(b) if a == :nil
      return opt(a) if b == :nil
      return opt(join(bare(a), bare(b), at)) if opt?(a) || opt?(b)
      return :str if [a, b].sort_by(&:to_s) == %i[safe str]
      raise Unsupported.new("a value that is sometimes #{show(a)} and sometimes #{show(b)}", at)
    end
    def show(t)
      case t
      when Array then t[0] == :opt ? "#{show(t[1])} or nil" : t[0] == :arr ? "a list of #{show(t[1])}" : t[1].to_s
      else { int: "Integer", str: "String", safe: "String", bool: "true/false", float: "Float", time: "Time", sym: "Symbol" }[t] || t.to_s end
    end
    def blood(t)
      case t
      when :int, :time then "i64"
      when :float then "f64"
      when :bool then "bool"
      when :str, :safe, :sym then "rt.S"
      when :nil then "Option<i64>"
      when Array then t[0] == :opt ? "Option<#{blood(t[1])}>" : "u32"
      else "u32" end
    end
    def zero(t)
      case blood(t)
      when "i64", "u32" then "0"
      when "f64" then "0.0"
      when "bool" then "false"
      when "rt.S" then "rt.S { v: 0 }"
      else ".None" end
    end
  end

  # One Blood function being written.
  class Fn
    attr_accessor :key, :file, :cls, :me, :vars, :format, :lines, :json, :depth
    attr_reader :hoisted
    def initialize(key, file:, cls: nil, me: nil, format: nil)
      @key, @file, @cls, @me, @format = key, file, cls, me, format
      @lines, @vars, @hoisted, @depth = [], {}, {}, 0
    end
  end

  class Compiler
    include Types
    attr_reader :app, :literals

    def initialize(app)
      @app = app
      @types = {}   # what earlier passes learned: [:var, function, name], [:ret, function], [:ivar, class, name]
      setup
    end

    # Whole program, again and again until no type changes. Methods are compiled once for each set of argument types.
    def run
      12.times do
        @changed = false
        @fns, @todo, @literals, @blob, @arrays, @tmp = {}, {}, {}, +"", {}, 0
        yield
        return self unless @changed
      end
      raise Unsupported.new("types that never settle")
    end

    def learn(key, type, at = nil)
      new = join(@types[key], type, at)
      @changed = true if new != @types[key]
      @types[key] = new
    end

    # A text of the program itself: it is put into request memory once, at the start.
    def text(s)
      s = s.to_s
      v = @literals[s] ||= begin
        at = @blob.bytesize
        @blob << s
        (at << 32) | s.bytesize
      end
      "rt.S { v: #{v} }"
    end
    attr_reader :blob
    def q(s) = '"' + s.gsub(/["\\$\n\t\r]/, '"' => '\"', "\\" => "\\\\", "$" => "$$", "\n" => '\n', "\t" => '\t', "\r" => '\r') + '"'

    # ---------- writing ----------

    def emit(s)
      flush
      @fn.lines << s
    end
    def tmp = "t#{@tmp += 1}"
    # Keeps a value that has effects, or that is used twice, in a name of its own.
    def hold(code, type)
      t = tmp
      emit "let #{t}: #{blood(type)} = #{code}"
      V.new(t, type)
    end
    def lines
      flush
      old, @fn.lines = @fn.lines, []
      r = yield
      flush
      [@fn.lines, r]
    ensure
      @fn.lines = old
    end
    # Page text is gathered, so that pieces that follow each other become one write.
    def page(s) = (@pending ||= +"") << s
    def flush
      return unless @pending
      s, @pending = @pending, nil
      @fn.lines << "cx.rt.lit(#{q(s)})"
    end

    def nope(what, node = nil) = raise(Unsupported.new(what, node && "#{@fn.file}:#{node.location.start_line}"))

    # ---------- types ----------

    def coerce(v, t, node = nil)
      return v if v.type == t
      return V.new(zero(t), t) if v.type == :never
      if opt?(t)
        return V.new(".None", t) if v.type == :nil
        return V.new("Option.Some(#{coerce(v, t[1], node).code})", t) unless opt?(v.type)
        return V.new(v.code, t) if blood(v.type) == blood(t)
      end
      return V.new(v.code, t) if [v.type, t].all? { %i[str safe].include?(_1) }
      return V.new("#{v.code}.to_f64()", t) if v.type == :int && t == :float
      nope("#{show(v.type)} where #{show(t)} is expected", node)
    end

    # A value that must be there: calling a method on nil raises, as in Ruby.
    def need(v, name)
      v = settle(v)
      return v unless opt?(v.type) || v.type == :nil
      if v.type == :nil
        emit "if true { fail cx.rt.nil_call(#{q(name.to_s)}) }"
        return V.new("0", :never)
      end
      t = tmp
      emit "let .Some(#{t}) = #{v.code} else { fail cx.rt.nil_call(#{q(name.to_s)}) }"
      V.new(t, v.type[1])
    end

    def truth(v)
      case v.type
      when :bool then v.code
      when :nil then "false"
      when [:opt, :bool] then "(#{v.code} ?? false)"
      else opt?(v.type) ? "#{v.code}.is_some()" : "true" end
    end

    # Joins the pieces of a text into one.
    def settle(v)
      return v unless v.parts
      return V.new(text(v.parts.join), v.type, v.parts.join) if v.parts.all?(String)
      return v.parts[0] if v.parts.size == 1 && v.parts[0].type == v.type
      at = tmp
      emit "let #{at} = cx.rt.begin()"
      v.parts.each { |p| add_text(p) }
      hold("cx.rt.done(#{at})", v.type)
    end
    def add_text(p)
      return emit("cx.rt.add(#{text(p)})") if p.is_a?(String)
      return p.parts.each { add_text(_1) } if p.parts
      case p.type
      when :str, :safe, :sym then emit "cx.rt.add(#{p.code})"
      when :int then emit "cx.rt.add_int(#{p.code})"
      when :nil then nil
      when :bool then emit "if #{p.code} { cx.rt.add(#{text("true")}) } else { cx.rt.add(#{text("false")}) }"
      else
        return some(p) { |x| add_text(x) } if opt?(p.type)
        nope "#{show(p.type)} inside a text"
      end
    end
    # Runs the block with the value where there is one.
    def some(v, otherwise = nil)
      t = tmp
      body, = lines { yield V.new(t, v.type[1]) }
      other, = otherwise ? lines { otherwise.call } : [[]]
      emit "if #{v.code} is .Some(#{t}) {"
      @fn.lines.concat(body)
      emit(other.any? ? "} else {" : "}")
      if other.any? then @fn.lines.concat(other); emit "}" end
    end

    # ---------- statements and expressions ----------

    NIL = V.new(".None", :nil)

    def body(node)
      return NIL unless node
      list = node.is_a?(Prism::StatementsNode) ? node.body : [node]
      list[0..-2].each { stmt(_1) }
      list.any? ? expr(list.last) : NIL
    end
    def stmt(node) = expr(node, used: false)

    def expr(node, used: true)
      m = :"on_#{node.type}"
      nope("`#{node.slice.lines.first.strip[0, 60]}` (#{node.type.to_s.delete_suffix("_node").tr("_", " ")})", node) unless respond_to?(m, true)
      %i[on_if_node on_unless_node on_case_node on_call_node].include?(m) ? send(m, node, used:) : send(m, node)
    rescue Unsupported => e
      e.at ||= "#{@fn.file}:#{node.location.start_line}"
      raise
    end

    def on_parentheses_node(n) = body(n.body)
    def on_statements_node(n) = body(n)
    def on_nil_node(_) = NIL
    def on_true_node(_) = V.new("true", :bool, true)
    def on_false_node(_) = V.new("false", :bool, false)
    def on_integer_node(n) = V.new(n.value.negative? ? "(0 - #{-n.value})" : n.value.to_s, :int, n.value)
    def on_float_node(n) = V.new(n.value.to_s, :float, n.value)
    def on_string_node(n) = V.new(text(n.unescaped), :str, n.unescaped)
    def on_symbol_node(n) = V.new(text(n.unescaped), :sym, n.unescaped.to_sym)
    def on_self_node(_) = @fn.me || nope("self here")
    def on_interpolated_string_node(n)
      V.new(nil, :str, nil, n.parts.flat_map { |p|
        next [p.unescaped] if p.is_a?(Prism::StringNode)
        v = expr(p.statements)
        v.lit.is_a?(String) ? [v.lit] : v.parts || [v]
      })
    end
    def on_array_node(n)
      vs = n.elements.map { settle(expr(_1)) }
      return V.new(nil, [:arr, :nil], []) if vs.empty?
      t = vs.map(&:type).reduce { |a, b| join(a, b) }
      pool = arrays(t)
      V.new(hold("#{pool}_new([#{vs.map { coerce(_1, t).code }.join(", ")}])", [:arr, t]).code.sub(/\A/, ""), [:arr, t], vs.all?(&:lit) ? vs.map(&:lit) : nil)
    end
    # Options: names the source spells out, values of any kind.
    def on_keyword_hash_node(n) = V.new(nil, :options, n.elements.to_h { |a| nope("** here", a) unless a.is_a?(Prism::AssocNode) && a.key.is_a?(Prism::SymbolNode) || a.key.is_a?(Prism::StringNode); [a.key.unescaped.to_sym, expr(a.value)] })
    def on_hash_node(n) = on_keyword_hash_node(n)
    # `form_with post:`
    def on_implicit_node(n) = expr(n.value)

    def arrays(t)
      b = blood(t)
      name = b.gsub(/\W+/, "_").delete_suffix("_").downcase
      @arrays[name] = b
      "cx.a_#{name}"
    end
    def slot(pool, v) = "#{pool}[#{v.code}.to_u64()]"

    # ---------- variables ----------

    def var(name, type)
      key = [:var, @fn.key, name]
      learn(key, @fn.depth.positive? && !@fn.vars.key?(name) ? opt(type) : type)
      @fn.vars[name] ||= V.new("v_#{name}", nil)
      @fn.hoisted[name] = @types[key]
      @fn.vars[name].type = @types[key]
      @fn.vars[name]
    end
    def on_local_variable_write_node(n)
      v = settle(expr(n.value))
      t = var(n.name, v.type)
      emit "#{t.code} = #{coerce(v, t.type, n).code}"
      V.new(t.code, t.type)
    end
    def on_local_variable_read_node(n) = @fn.vars[n.name] || NIL
    def on_local_variable_operator_write_node(n)
      v = binary(@fn.vars[n.name] || NIL, n.binary_operator, expr(n.value), n)
      t = var(n.name, v.type)
      emit "#{t.code} = #{coerce(v, t.type, n).code}"
      t
    end

    # Instance variables: a controller's live for the request; a model's are its record's.
    def ivar(name)
      c = @fn.cls
      @ivars[[c, name]] = @types[[:ivar, c, name]]
      "cx.iv_#{c.gsub(/\W/, "")}_#{name.to_s.delete("@")}"
    end
    def on_instance_variable_read_node(n)
      t = @types[[:ivar, @fn.cls, n.name]] or return NIL
      V.new(ivar(n.name), opt(t))
    end
    def on_instance_variable_write_node(n)
      v = settle(expr(n.value))
      learn([:ivar, @fn.cls, n.name], bare(v.type)) unless v.type == :nil
      t = @types[[:ivar, @fn.cls, n.name]] or return NIL
      emit "#{ivar(n.name)} = #{coerce(v, opt(t), n).code}"
      v
    end
    def on_instance_variable_or_write_node(n)
      learn([:ivar, @fn.cls, n.name], nil)
      now = on_instance_variable_read_node(n)
      code, = lines { @fn.depth += 1; on_instance_variable_write_node(n); @fn.depth -= 1 }
      emit "if !(#{truth(now)}) {"
      @fn.lines.concat(code)
      emit "}"
      on_instance_variable_read_node(n)
    end

    # ---------- branches ----------

    def on_if_node(n, used: true)
      branch(-> { truth(expr(n.predicate)) }, n.statements, n.subsequent.is_a?(Prism::ElseNode) ? n.subsequent.statements : n.subsequent, used)
    end
    def on_unless_node(n, used: true)
      branch(-> { "!(#{truth(expr(n.predicate))})" }, n.statements, n.else_clause&.statements, used)
    end
    def on_else_node(n) = body(n.statements)

    def branch(cond, yes, no, used)
      c = cond.call
      return body(yes) if c == "true"
      return body(no) if c == "false"
      @fn.depth += 1
      seen = @fn.vars.keys
      a, x = lines { v = body(yes); used ? settle(v) : v }
      b, y = lines { v = body(no); used ? settle(v) : v }
      @fn.depth -= 1
      if used
        t = join(x.type, y.type)
        if t == :nil || t == :never then used = false else
          r = tmp
          emit "let #{r}: #{blood(t)} = #{zero(t)}"
          a << "#{r} = #{coerce(x, t).code}" unless x.type == :never
          b << "#{r} = #{coerce(y, t).code}" unless y.type == :never
        end
      end
      emit "if #{c} {"
      @fn.lines.concat(a)
      if b.any? then emit "} else {"; @fn.lines.concat(b) end
      emit "}"
      used ? V.new(r, t) : x.type == :never && y.type == :never ? V.new("0", :never) : NIL
    end

    def on_and_node(n) = both(n, true)
    def on_or_node(n) = both(n, false)
    # `a || b` gives one of them, and looks at b only when it must.
    def both(n, stop_on_false)
      a = settle(expr(n.left))
      @fn.depth += 1
      code, b = lines { settle(expr(n.right)) }
      @fn.depth -= 1
      ta = !stop_on_false && opt?(a.type) && a.type[1] != :bool ? a.type[1] : a.type
      return b if a.type == :nil && !stop_on_false && code.empty?
      t = join(a.type == :nil ? nil : ta, b.type)
      r = tmp
      emit "let #{r}: #{blood(t)} = #{zero(t)}"
      go = stop_on_false ? truth(a) : "!(#{truth(a)})"
      emit "if #{go} {"
      @fn.lines.concat(code)
      emit "#{r} = #{coerce(b, t).code}" unless b.type == :never
      unless a.type == :nil
        emit "} else {"
        if ta == a.type then emit "#{r} = #{coerce(a, t).code}" else emit "if #{a.code} is .Some(x) { #{r} = #{coerce(V.new("x", ta), t).code} }" end
      end
      emit "}"
      V.new(r, t)
    end

    def on_return_node(n)
      v = n.arguments ? settle(expr(n.arguments.arguments[0])) : NIL
      give(v)
      V.new("0", :never)
    end
    def give(v)
      learn([:ret, @fn.key], v.type)
      t = @types[[:ret, @fn.key]]
      emit(t.nil? || t == :nil || t == :never ? "return .None" : "return #{coerce(v, t).code}")
    end

    # ---------- methods ----------

    # Compiles `name` for these argument types, once, and returns how to call it.
    def function(key, name, args: {}, **opts, &block)
      unless @fns.key?(key)
        @fns[key] = nil
        outer, @fn, held, @pending = @fn, Fn.new(key, **opts), @pending, nil
        args.each { |k, t| @fn.vars[k] = V.new("v_#{k}", t) unless k == :self }
        last = block.call
        flush
        give(settle(last)) unless last.type == :never
        t = @types[[:ret, key]]
        t = :nil if t.nil? || t == :never
        head = "fn #{name}(#{["mut cx: Cx", *args.map { |k, ty| "#{k == :self ? "me" : "v_#{k}"}: #{blood(ty)}" }].join(", ")}) -> #{blood(t)} needs { #{NEEDS} } fails { rt.Raise } {"
        lets = @fn.hoisted.map { |k, ty| "let v_#{k}: #{blood(ty)} = #{zero(ty)}" }
        copies = [] # a parameter that is assigned to again needs a name of its own
        (@fn.hoisted.keys & args.keys).each { |k| lets.reject! { _1.start_with?("let v_#{k}:") }; copies << "let v_#{k}: #{blood(args[k])} = v_#{k}" }
        @fns[key] = [head, *copies, *lets, *@fn.lines, (last.type == :never ? "fail rt.Raise {}" : nil), "}"].compact
        @fn, @pending = outer, held
      end
      name
    end
    NEEDS = "rt.Sqlite, std.sys.Random, std.sys.Clock"
    def ret(key) = (t = @types[[:ret, key]]; t.nil? || t == :never ? :nil : t)

    # A method the app wrote.
    def call_def(owner, me, d, args, node)
      ps = d.parameters
      nope("this kind of parameter", d) if ps && (ps.rest || ps.keywords.any? || ps.optionals.any? || ps.block || ps.posts.any?)
      names = (ps&.requireds || []).map(&:name)
      vals = args.map { settle(_1) }
      raise Unsupported.new("wrong number of arguments (given #{vals.size}, expected #{names.size})") if vals.size != names.size
      types = names.zip(vals.map(&:type)).to_h
      types = { self: me.type }.merge(types) if me
      key = [owner, d.name, types]
      nm = "m_#{owner.gsub(/\W/, "_")}_#{d.name.to_s.gsub("?", "_q").gsub("!", "_x").gsub("=", "_set")}_#{fn_id(key)}"
      klass, = app.find_def(owner, d.name)
      function(key, nm, args: types, file: klass.file, cls: owner, me: me && V.new("me", me.type)) { body(d.body) }
      code = "#{nm}(#{["mut cx", *(me ? [me.code] : []), *vals.map(&:code)].join(", ")})?"
      t = ret(key)
      if t == :nil then emit "let _ = #{code}"; return NIL end
      hold(code, t)
    end
    def fn_id(key) = (@ids ||= {})[key] ||= @ids.size

    def on_call_node(n, used: true)
      args = n.arguments&.arguments || []
      return safe_call(n, used) if n.safe_navigation?
      if n.receiver.nil?
        r = free_call(n, args, used) and return r
        nope "`#{n.name}`", n
      end
      if n.receiver.is_a?(Prism::ConstantReadNode)
        r = const_call(n.receiver.name.to_s, n, args) and return r
        nope "`#{n.receiver.name}.#{n.name}`", n
      end
      return V.new("!(#{truth(expr(n.receiver))})", :bool) if n.name == :!
      me = expr(n.receiver)
      return nil_query(me) if n.name == :nil?
      typed_call(me, n, args, used) or nope("`#{n.name}` on #{show(me.type)}", n)
    end
    def nil_query(me) = V.new(opt?(me.type) ? "!(#{me.code}.is_some())" : (me.type == :nil).to_s, :bool)
    def safe_call(n, used)
      me = settle(expr(n.receiver))
      return NIL if me.type == :nil
      return typed_call(me, n, n.arguments&.arguments || [], used) || nope("`#{n.name}`", n) unless opt?(me.type)
      t = tmp
      code, v = lines { settle(typed_call(V.new(t, me.type[1]), n, n.arguments&.arguments || [], used) || nope("`#{n.name}`", n)) }
      r = opt(v.type)
      out = tmp
      emit "let #{out}: #{blood(r)} = .None" unless r == :nil
      emit "if #{me.code} is .Some(#{t}) {"
      @fn.lines.concat(code)
      emit "#{out} = #{coerce(v, r).code}" unless r == :nil
      emit "}"
      r == :nil ? NIL : V.new(out, r)
    end

    BINARY = %i[+ - * / % < > <= >= == !=]
    def typed_call(me, n, args, used)
      return binary(me, n.name, expr(args[0]), n) if BINARY.include?(n.name) && args.size == 1
      if %i[present? blank?].include?(n.name)
        b = blank(settle(me))
        return V.new(n.name == :blank? ? b : "!(#{b})", :bool)
      end
      me = need(me, n.name) unless n.name == :to_s && opt?(me.type)
      kind = me.type.is_a?(Array) ? me.type[0] : me.type
      m = :"#{kind}_call"
      respond_to?(m, true) ? send(m, me, n, args, used) : nil
    end

    def blank(v)
      case v.type
      when :nil then "true"
      when :str, :safe, :sym then "cx.rt.blank(#{v.code})"
      when :bool then "!#{v.code}"
      when Array
        return "(match #{v.code} { .Some(x) => #{blank(V.new("x", v.type[1]))}, .None => true })" if v.type[0] == :opt
        return "#{slot(arrays(v.type[1]), v)}.is_empty()" if v.type[0] == :arr
        "false"
      else "false" end
    end

    def binary(a, op, b, n)
      a, b = settle(a), settle(b)
      return equal(a, b, op == :!=) if %i[== !=].include?(op)
      a, b = need(a, op), need(b, :coerce)
      case [a.type, b.type]
      when %i[int int]
        case op
        when :+, :-, :* then hold("cx.rt.#{{ :+ => :iadd, :- => :isub, :* => :imul }[op]}(#{a.code}, #{b.code})?", :int)
        when :/, :%
          nope("division by a value that may be zero", n) unless b.lit && b.lit > 0
          V.new(op == :/ ? "std.num.div_floor(#{a.code}, #{b.code})" : "std.num.rem_euclid(#{a.code}, #{b.code})", :int)
        else V.new("(#{a.code} #{op} #{b.code})", :bool) end
      when %i[float float], %i[int float], %i[float int]
        x, y = coerce(a, :float).code, coerce(b, :float).code
        V.new("(#{x} #{op} #{y})", %i[+ - * / %].include?(op) ? :float : :bool)
      when %i[time time] then %i[< > <= >=].include?(op) ? V.new("(#{a.code} #{op} #{b.code})", :bool) : nil
      when %i[str str], %i[safe safe], %i[str safe]
        op == :+ ? V.new(nil, a.type == b.type ? a.type : :str, nil, [a, b]) : nil
      end || nope("`#{op}` between #{show(a.type)} and #{show(b.type)}", n)
    end
    def equal(a, b, no)
      c = if a.type == :nil || b.type == :nil then nil_query(a.type == :nil ? b : a).code
          elsif bare(a.type) != bare(b.type) && ![a.type, b.type].map { bare(_1) }.all? { %i[str safe].include?(_1) } then "false"
          elsif !opt?(a.type) && !opt?(b.type) then same(a.code, b.code, a.type)
          else
            x, y = coerce(a, opt(a.type)).code, coerce(b, opt(b.type)).code
            "(match (#{x}, #{y}) { (.Some(x), .Some(y)) => #{same("x", "y", bare(a.type))}, (.None, .None) => true, _ => false })"
          end
      V.new(no ? "!(#{c})" : c, :bool)
    end
    def same(a, b, t) = %i[str safe sym].include?(t) ? "cx.rt.same(#{a}, #{b})" : t.is_a?(Array) && t[0] == :obj ? "(#{a} == #{b} || same_#{t[1]}(cx, #{a}, #{b}))" : "(#{a} == #{b})"

    # ---------- built-in types ----------

    def str_call(me, n, args, _used)
      case n.name
      when :to_s, :html_safe then V.new(me.code, n.name == :to_s ? me.type : :safe, me.lit, me.parts)
      when :to_sym then V.new(me.code, :sym)
      when :length, :size then V.new("cx.rt.chars(#{settle(me).code})", :int)
      when :empty? then V.new("(#{settle(me).code}.len() == 0)", :bool)
      when :to_i then V.new("(cx.rt.cast_int(#{settle(me).code}) ?? 0)", :int)
      end
    end
    def safe_call_type = nil
    alias sym_call str_call
    def int_call(me, n, _args, _used)
      case n.name
      when :to_s then V.new(nil, :str, nil, [me])
      when :to_i then me
      when :zero? then V.new("(#{me.code} == 0)", :bool)
      when :positive? then V.new("(#{me.code} > 0)", :bool)
      when :negative? then V.new("(#{me.code} < 0)", :bool)
      when :even? then V.new("(#{me.code} % 2 == 0)", :bool)
      when :odd? then V.new("(#{me.code} % 2 != 0)", :bool)
      end
    end
    def bool_call(me, n, _args, _used) = n.name == :to_s ? V.new(nil, :str, nil, [me]) : nil

    def arr_call(me, n, args, used)
      t = me.type[1]
      pool = arrays(t)
      me = hold(me.code, me.type) unless me.code.match?(/\A\w+\z/)
      len = "#{slot(pool, me)}.len()"
      case n.name
      when :length, :size, :count then args.empty? && !n.block ? V.new("#{len}.to_i64()", :int) : nil
      when :empty?, :none? then V.new("(#{len} == 0)", :bool)
      when :any? then n.block ? nil : V.new("(#{len} > 0)", :bool)
      when :first then V.new("(if #{len} > 0 { Option.Some(#{slot(pool, me)}[0]) } else { .None })", opt(t))
      when :<<, :push then v = coerce(settle(expr(args[0])), t, n); emit "#{slot(pool, me)}.push(#{v.code})"; me
      when :each then each(pool, me, t, n.block); me
      when :map
        out = nil
        code, = lines { each(pool, me, t, n.block) { |v| out = settle(v); emit "@@.push(#{out.code})" } }
        list = hold("#{arrays(out.type)}_new([])", [:arr, out.type])
        @fn.lines.concat(code.map { _1.sub("@@", slot(arrays(out.type), list)) })
        list
      end
    end

    # Blocks are written out where they are called: no closure, no call.
    def each(pool, me, t, block)
      name = block.parameters&.parameters&.requireds&.first&.name
      i, x = tmp, tmp
      inner, = lines { scope(name ? { name => V.new(x, t) } : {}) { @fn.depth += 1; v = body(block.body); yield v if block_given?; @fn.depth -= 1 } }
      emit "let #{i}: u64 = 0"
      emit "while #{i} < #{slot(pool, me)}.len() {"
      emit "let #{x} = #{slot(pool, me)}[#{i}]" if name
      emit "#{i} += 1"
      @fn.lines.concat(inner)
      emit "}"
    end
    # Names a block brings are its own.
    def scope(names)
      old = names.keys.to_h { [_1, @fn.vars[_1]] }
      @fn.vars.merge!(names)
      yield
    ensure
      old.each { |k, v| v ? @fn.vars[k] = v : @fn.vars.delete(k) }
    end
  end
end
