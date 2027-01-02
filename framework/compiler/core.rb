require_relative "app"

module Bor
  # A compiled value. `code` is a Blood expression without effects, `type` what it holds, `lit` its value when the source
  # already says it (a symbol, a string, a hash of options), `parts` the pieces of a text that need not be joined yet.
  # `root` is where a hash that grows is kept, so that what is put into it is known there too.
  V = Struct.new(:code, :type, :lit, :parts, :root)

  # Types: :int :float :bool :str :sym :time :nil, :safe (HTML that is escaped already), [:opt, T], [:arr, T], [:obj, "Post"],
  # [:rel, "Post"], and what Rails hands out (:params, [:attrs, names], [:errors, "Post"], :error, [:form, ...], :format, :json).
  module Types
    module_function
    def opt(t) = t == :nil || (t.is_a?(Array) && t[0] == :opt) ? t : [:opt, t]
    def opt?(t) = t.is_a?(Array) && t[0] == :opt
    def bare(t) = opt?(t) ? bare(t[1]) : t
    def join(a, b, at = nil)
      return b if a.nil? || a == :never
      return a if b.nil? || b == :never || a == b
      return opt(b) if a == :nil
      return opt(a) if b == :nil
      return opt(join(bare(a), bare(b), at)) if opt?(a) || opt?(b)
      raise Unsupported.new("a text that is sometimes HTML and sometimes not", at) if [a, b].sort_by(&:to_s) == %i[safe str]
      raise Unsupported.new("a value that is sometimes #{show(a)} and sometimes #{show(b)}", at)
    end
    def show(t)
      case t
      when Array then t[0] == :opt ? "#{show(t[1])}#{"," if t[1].is_a?(Array) && %i[arr hash set].include?(t[1][0])} or nil" : t[0] == :arr ? "a list of #{show(t[1])}" : t[0] == :enum ? "#{t[1]}##{t[2]}" : t[1].to_s
      else { int: "Integer", str: "String", safe: "String", bool: "true/false", float: "Float", time: "Time", sym: "Symbol" }[t] || t.to_s end
    end
    def blood(t)
      case t
      when :int, :time, :span then "i64"
      when :float then "f64"
      when :bool then "bool"
      when :str, :safe, :sym then "rt.S"
      when :nil then "Option<i64>"
      when :date then "i64"
      when Array then t[0] == :opt ? "Option<#{blood(t[1])}>" : t[0] == :enum ? "i64" : t[0] == :required ? "rt.S" : "u32"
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
    # `cls` is the controller, whose instance variables a page shares; `mod` is where names are looked up; `kind` says what self is.
    attr_accessor :params, :key, :file, :cls, :me, :vars, :format, :lines, :json, :depth, :mod, :kind, :action, :block
    # A method written out inside another has names of its own (`prefix`), gives its value to `ret`, and yields to `blk`.
    attr_accessor :prefix, :ret, :blk, :frames
    attr_reader :hoisted
    def initialize(key, file:, cls: nil, me: nil, format: nil, mod: nil, kind: nil, action: nil)
      @key, @file, @cls, @me, @format, @mod, @kind, @action = key, file, cls, me, format, mod, kind, action
      @lines, @vars, @hoisted, @depth, @prefix, @frames = [], {}, {}, 0, "", 0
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
      12.times do |pass|
        File.write(ENV["BOR_PASSES"], "#{Process.pid} pass #{pass + 1} at #{Process.clock_gettime(Process::CLOCK_MONOTONIC).round} s, #{@fns&.size.to_i} functions, #{@types.size} kinds learned\n", mode: "a") if ENV["BOR_PASSES"]
        @changed = false
        @left = {}
        @fns, @todo, @literals, @blob, @arrays, @tmp = {}, {}, {}, +"", {}, 0
        yield
        return self unless @changed
      end
      raise Unsupported.new("types that never settle")
    end

    # Something was left out of this pass: what was compiled for it alone must not stay.
    def once_more = @changed = true
    # What of a route's page is left to Rails.
    def left_by(r) = (@fn_deps[[:action, "#{r.controller.camelize}Controller", r.action]] || {}).keys.filter_map { |k| k[1] if k.is_a?(Array) && k[0] == :left }

    def learn(key, type, at = nil)
      # Not known yet: nothing is learned from it, and what is known stays.
      return if type.nil?
      type = type[1] while type.is_a?(Array) && type[0] == :opt && opt?(type[1])
      new = join(@types[key], type, at)
      if new != @types[key]
        @changed = true
        File.write(ENV["BOR_PASSES"], "  #{key.inspect[0, 200]}: #{show(@types[key]) rescue "?"} -> #{show(new) rescue "?"}\n"[0, 600], mode: "a") if ENV["BOR_LEARNED"]
      end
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
      done = true
      [@fn.lines, r]
    ensure
      # What was gathered for a page in lines that came to nothing goes with them.
      @pending = nil unless done
      @fn.lines = old
    end
    # Page text is gathered, so that pieces that follow each other become one write.
    def page(s) = (@pending ||= +"") << s
    def flush
      return unless @pending
      s, @pending = @pending, nil
      @fn.lines << "cx.rt.lit(#{q(s)})"
    end

    def nope(what, node = nil)
      STDERR.puts caller.grep(/on_|call_def|action/).first(30) if ENV["NOPE"] && what.include?(ENV["NOPE"])
      raise(Unsupported.new(what, node && "#{@fn.file}:#{node.location.start_line}"))
    end

    # ---------- types ----------

    def coerce(v, t, node = nil)
      return v if v.type == t
      return V.new(zero(t), t) if v.type == :never
      if opt?(t)
        return V.new(".None", t) if v.type == :nil
        # A number the source spells out is told its kind: Blood cannot always tell.
        return V.new("Option.Some(#{v.lit.negative? ? "(0i64 - #{-v.lit})" : "#{v.lit}i64"})", t) if t[1] == :int && v.type == :int && v.lit.is_a?(Integer)
        return V.new("Option.Some(#{coerce(v, t[1], node).code})", t) unless opt?(v.type)
        return V.new(v.code, t) if blood(v.type) == blood(t)
      end
      return V.new(v.code, t) if [v.type, t].all? { %i[str safe].include?(_1) }
      # Numbers alone (`2.hours.to_i`) have no kind of their own in Blood until a name gives them one.
      return V.new("#{v.lit ? "#{v.lit}i64" : v.code.match?(/[a-z_]/) ? v.code : hold(v.code, :int).code}.to_f64()", t) if v.type == :int && t == :float
      nope("#{show(v.type)} where #{show(t)} is expected", node)
    end

    # A value that must be there: calling a method on nil raises, as in Ruby.
    def need(v, name)
      v = settle(v)
      return v unless opt?(v.type) || v.type == :nil
      if v.type == :nil
        emit "if true { fail cx.rt.nil_at(#{q(name.to_s)}, #{q(where_now)}) }"
        return V.new("0", :never)
      end
      v = hold(v.code, v.type) if v.code.start_with?("(")
      t = tmp
      emit "let .Some(#{t}) = #{v.code} else { fail cx.rt.nil_at(#{q(name.to_s)}, #{q(where_now)}) }"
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
      v = V.new(v.code, :str) if v.type.is_a?(Array) && v.type[0] == :required
      return v unless v.parts
      if v.parts[0] == :list
        t = v.type[1]
        nope("a list of different kinds of thing") if t == :mixed
        return hold("#{arrays(t)}_new([#{v.parts[1].map { coerce(settle(_1), t).code }.join(", ")}])", v.type).then { V.new(_1.code, _1.type, v.lit) }
      end
      return v if v.type == :range || v.type == :bounds
      return V.new(text(v.parts.join), v.type, v.parts.join) if v.parts.all?(String)
      return settle(v.parts[0]) if v.parts.size == 1 && v.parts[0].type == v.type
      at = tmp
      ps = v.parts.map { ready(_1) }
      emit "let #{at} = cx.rt.begin()"
      ps.each { |p| add_text(p) }
      hold("cx.rt.done(#{at})", v.type)
    end
    # A piece that is itself built needs to be there before the text around it is begun.
    def ready(p)
      return p unless p.is_a?(V)
      return V.new(p.code, p.type, p.lit, p.parts.map { ready(_1) }, p.root) if p.parts && p.parts[0] != :list
      %i[date ztime caught caught_class json jsonx].include?(p.type) ? to_text(p) : p
    end
    def add_text(p)
      return emit("cx.rt.add(#{text(p)})") if p.is_a?(String)
      return p.parts.each { add_text(_1) } if p.parts
      p = to_text(p)
      return add_text(p) if p.parts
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

    NIL = V.new(".None", :nil).freeze

    def body(node)
      return NIL unless node
      list = node.is_a?(Prism::StatementsNode) ? node.body : [node]
      # What stands after something that never comes back (a return, a raise) is not part of the program.
      list[0..-2].each_with_index do |x, i|
        return V.new("0", :never) if stmt(x).then { |v| v.is_a?(V) && v.type == :never }
        # After `return unless allowed?` the rest is a branch like any other: when it cannot be compiled, only the requests
        # that come to it are Rails'. Not for an action itself, which would then be compiled for nothing.
        if guard?(x) && !at_the_action?
          # Its lines are gathered apart, so that a rest that cannot be compiled takes only itself away and not the guard
          # and what stands before it.
          code, v = lines { or_rails(node) { body_of(list[(i + 1)..]) } }
          @fn.lines.concat(code)
          return v.lit.is_a?(StandardError) ? V.new("0", :never) : v
        end
      end
      list.any? ? expr(list.last) : NIL
    end
    def body_of(list) = body(Prism::StatementsNode === list ? list : Rest.new(list))
    # The statements left of a body.
    Rest = Struct.new(:body) do
      def is_a?(k) = k == Prism::StatementsNode || super
      def compact_child_nodes = body
      def type = :statements_node
      def location = body[0].location
      def slice = body.map(&:slice).join("\n")
    end
    def guard?(n)
      return false unless n.is_a?(Prism::IfNode) || n.is_a?(Prism::UnlessNode)
      leaves = ->(x) { x.is_a?(Prism::ReturnNode) || (!x.is_a?(Prism::BlockNode) && !x.is_a?(Prism::LambdaNode) && x.compact_child_nodes.any?(&leaves)) }
      leaves[n]
    end
    # Whether the code is the action's own, not a method it calls or a callback.
    def at_the_action?
      d = @fn.def_node
      return false unless @fn.kind == :controller && d.respond_to?(:name)
      note(:is_action, d.name.to_s)
      d.name.to_s == @fn.raw_action.to_s
    end
    # File and line of what is being compiled, for what the log says.
    def where_now = "#{@fn.file}:#{@line}"
    def stmt(node) = expr(node, used: false)

    def expr(node, used: true)
      nope("nothing where a value is expected") if node.nil?
      m = :"on_#{node.type}"
      @line = node.location.start_line if node.location
      nope("`#{node.slice.lines.first.strip[0, 60]}` (#{node.type.to_s.delete_suffix("_node").tr("_", " ")})", node) unless respond_to?(m, true)
      %i[on_if_node on_unless_node on_case_node on_call_node].include?(m) ? send(m, node, used:) : send(m, node)
    rescue Unsupported => e
      e.at ||= node ? "#{@fn.file}:#{node.location.start_line}" : @fn.file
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
        # "one #{a} " \ "two #{b}": texts side by side are one text
        v = p.is_a?(Prism::InterpolatedStringNode) ? expr(p) : expr(p.statements)
        v.lit.is_a?(String) ? [v.lit] : v.parts || [v]
      })
    end
    def on_array_node(n)
      return spliced(n) if n.elements.any?(Prism::SplatNode)
      # A list written inside a list keeps its things apart, so that a block that names them gets each as it is.
      vs = n.elements.map { settle(expr(_1)) }
      list_of(vs, vs.all? { !_1.lit.nil? } ? vs.map(&:lit) : nil)
    end
    # The classes a rescue names: one, or with a star the list a constant holds (`rescue *HANDLED`).
    def rescued(e, clause)
      e = e.expression if e.is_a?(Prism::SplatNode) && e.expression
      if e.is_a?(Prism::ConstantReadNode) || e.is_a?(Prism::ConstantPathNode)
        k = @app.const(e.slice.delete_prefix("::"), e.slice.start_with?("::") ? nil : @fn.mod)
        return [k] if k.is_a?(Module)
        return k if k.is_a?(Array) && k.any? && k.all?(Module)
      end
      v = expr(e)
      v.type.is_a?(Array) && v.type[0] == :class ? [v.type[1]] : v.lit.is_a?(Array) && v.lit.all?(Class) ? v.lit : nope("this rescue", clause)
    end
    def on_range_node(n)
      a, b = need(expr(n.left), :to_int), need(expr(n.right), :to_int)
      nope("this range", n) unless a.type == :int && b.type == :int
      b = binary(b, :-, from_ruby(1), n) if n.exclude_end?
      V.new(nil, :range, nil, [a, b])
    end
    # Options: names the source spells out, values of any kind.
    def on_keyword_hash_node(n) = V.new(nil, :options, n.elements.to_h { |a| nope("** here", a) unless a.is_a?(Prism::AssocNode) && a.key.is_a?(Prism::SymbolNode) || a.key.is_a?(Prism::StringNode); [a.key.unescaped.to_sym, expr(a.value)] })
    def on_hash_node(n) = on_keyword_hash_node(n)
    # `form_with post:`
    def on_implicit_node(n) = expr(n.value)

    def arrays(t)
      b = blood(t)
      name = b.gsub(/\W+/, "_").delete_suffix("_").downcase
      name = short_name(name) if respond_to?(:short_name, true)
      @arrays[name] = b
      "cx.a_#{name}"
    end
    def slot(pool, v) = "#{pool}[#{v.code}.to_u64()]"

    # ---------- variables ----------

    def var(name, type)
      full = :"#{@fn.prefix}#{@fn.renamed&.[](name) || name}"
      key = [:var, @fn.key, full]
      # A parameter that is given a new value keeps room for what it came with.
      if (old = @fn.vars[name]) && old.type && !@fn.hoisted.key?(full) && old.code == "v_#{full}" then learn(key, old.type) end
      # A parameter is of the kind it came as, too.
      if (own = @fn.params&.[](name)) && @fn.vars[name]&.code == "v_#{full}" then learn(key, own) end
      late = @fn.depth.positive? && !@fn.vars.key?(name)
      learn(key, late ? opt(type) : type)
      # Such a name holds nothing until it is given something, each time its block or method is gone into again: it
      # is emptied where that begins (blocks.rb with_ctx), or what it held the time before would still be there.
      (@fresh ||= {}.compare_by_identity)[@fn]&.last&.push(full) if late
      # A name that stood for something only the compiler held is a variable of the program from here on.
      @fn.vars.delete(name) if @fn.vars[name] && @fn.vars[name].code.nil?
      # A value that stood for the name so far (nil, or one only the compiler holds) may stand for others too.
      @fn.vars[name] = V.new("v_#{full}", nil) unless @fn.vars[name]&.code == "v_#{full}" && !@fn.vars[name].frozen?
      @fn.hoisted[full] = @types[key]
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

    # Whose instance variable it is; that this function asks for its kind is written down (share.rb).
    def asks_ivar(name)
      note(:ivar, name) unless @fn.kind == :model
      @fn.raw_cls
    end
    # Instance variables: a controller's live for the request; a model's are its record's.
    def ivar(name)
      c = asks_ivar(name)
      @ivars[[c, name]] = @types[[:ivar, c, name]]
      "cx.#{ivar_name(c, name)}"
    end
    def ivar_name(c, name) = "iv_#{c.to_s.gsub("::", "_")}_#{name.to_s.delete("@")}"
    def on_instance_variable_read_node(n)
      t = @types[[:ivar, asks_ivar(n.name), n.name]] or return NIL
      V.new(ivar(n.name), opt(t))
    end
    def on_instance_variable_write_node(n)
      v = settle(expr(n.value))
      learn([:ivar, asks_ivar(n.name), n.name], bare(v.type)) unless v.type == :nil
      t = @types[[:ivar, asks_ivar(n.name), n.name]] or return NIL
      emit "#{ivar(n.name)} = #{coerce(v, opt(t), n).code}"
      v
    end
    def on_instance_variable_or_write_node(n)
      learn([:ivar, asks_ivar(n.name), n.name], nil)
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

    # What one side of a branch gives, when the other never ends, is used after the branch: whatever of it has a name
    # inside that side gets one outside.
    def outward(side, v)
      if v.parts && v.parts[0] == :list then return list_of(v.parts[1].map { outward(side, _1) }) end
      if v.type == :options && v.lit.is_a?(Hash)
        lit = v.lit.transform_values do |x|
          y = outward(side, x)
          if (on = maybe(x))
            r = tmp
            emit "let #{r}: bool = false"
            side << "#{r} = #{on}"
            y = V.new(y.code, y.type, y.lit, y.parts)
            (@maybe ||= {}.compare_by_identity)[y] = r
          end
          y
        end
        return V.new(nil, :options, lit)
      end
      return v if !v.lit.nil? || v.type == :nil || v.type == :never || (static?(v) && v.code.to_s.empty?)
      nope("#{show(v.type)} out of one side of a branch") if static?(v)
      more, v = lines { settle(v) }
      side.concat(more)
      r = tmp
      emit "let #{r}: #{blood(v.type)} = #{zero(v.type)}"
      side << "#{r} = #{v.code}"
      V.new(r, v.type)
    end
    def branch(cond, yes, no, used)
      c = cond.call
      return body(yes) if c == "true"
      return body(no) if c == "false"
      @fn.depth += 1
      seen = @fn.vars.keys
      pair = ->(v) { v.parts && v.parts[0] == :list && v.parts[1].size.between?(1, 6) }
      a, x = lines { or_rails(yes) { v = body(yes); used && !pair.(v) ? settle(v) : v } }
      b, y = lines { or_rails(no) { v = body(no); used && !pair.(v) ? settle(v) : v } }
      # What compiles on neither side does not compile.
      raise x.lit if x.lit.is_a?(StandardError) && y.lit.is_a?(StandardError)
      x, y = [x, y].map { |v| v.lit.is_a?(StandardError) ? V.new("0", :never) : v }
      @fn.depth -= 1
      # Two hashes the compiler holds become one whose values are chosen when the program runs (hashes.rb).
      return either_options(c, a, x, b, y) if used && x.type == :options && y.type == :options && x.lit && y.lit
      # (on ? 1..n : n..n): a range whose two ends are chosen.
      if used && [x, y].all? { |v| v.type == :range && v.parts && v.parts.all? { |p| p.type == :int } }
        ends = [0, 1].map { t = tmp; emit "let #{t}: i64 = 0"; t }
        [[a, x], [b, y]].each { |side, v| ends.each_with_index { |t, i| side << "#{t} = #{v.parts[i].code}" } }
        emit "if #{c} {"
        @fn.lines.concat(a)
        emit "} else {"
        @fn.lines.concat(b)
        emit "}"
        return V.new(nil, :range, nil, ends.map { V.new(_1, :int) })
      end
      # [idle, life] on each side, not all of one kind: each place in the list is chosen by itself.
      lists = [x, y].map { |v| v.parts[1] if v.parts && v.parts[0] == :list }
      if used && lists.all? && lists[0].size == lists[1].size && lists[0].any? && x.type != y.type
        made = lists[0].zip(lists[1]).map do |p, q|
          more, p = lines { settle(p) }
          a.concat(more)
          more, q = lines { settle(q) }
          b.concat(more)
          t = join(p.type, q.type)
          next NIL if t == :nil
          r = tmp
          emit "let #{r}: #{blood(t)} = #{zero(t)}"
          [[a, p], [b, q]].each { |side, v| more, v = lines { coerce(v, t) }; side.concat(more); side << "#{r} = #{v.code}" }
          V.new(r, t)
        end
        emit "if #{c} {"
        @fn.lines.concat(a)
        emit "} else {"
        @fn.lines.concat(b)
        emit "}"
        return list_of(made)
      end
      if used
        if pair.(x) then more, x = lines { settle(x) }; a.concat(more) end
        if pair.(y) then more, y = lines { settle(y) }; b.concat(more) end
      end
      # One side is something only the compiler holds: it comes out as it is when the other side never ends, and
      # as a value of the program when the other side gives one.
      if used && [x, y].any? { |v| static?(v) && !(v.parts && v.parts[0] == :list) }
        if x.type == :never || y.type == :never
          x = x.type == :never ? x : outward(a, x)
          y = y.type == :never ? y : outward(b, y)
          emit "if #{c} {"
          @fn.lines.concat(a)
          if b.any? then emit "} else {"; @fn.lines.concat(b) end
          emit "}"
          return x.type == :never ? y : x
        end
        x, y = real_in(a, x), real_in(b, y)
      end
      # A range is two ends the compiler holds, not a value of the program: chosen by a test, with ends that are not
      # both whole numbers on both sides (that case is above), there is nothing to put in the one place.
      if used && x.type != :never && y.type != :never && [x, y].any? { |v| %i[range bounds].include?(v.type) && v.code.nil? }
        nope("a range chosen by a test (#{[x, y].map { |v| v.parts ? v.parts.map { show(_1.type) }.join("..") : show(v.type) }.join(" or ")})")
      end
      if used
        x, y = blend(x, y)
        t = join(x.type, y.type)
        if t == :nil || t == :never then used = false else
          r = tmp
          emit "let #{r}: #{blood(t)} = #{zero(t)}"
          # What it takes to make one of them fit belongs to its own side.
          [[a, x], [b, y]].each do |side, v|
            next if v.type == :never
            more, fit = lines { coerce(v, t) }
            side.concat(more)
            side << "#{r} = #{fit.code}"
          end
        end
      end
      emit "if #{c} {"
      @fn.lines.concat(a)
      if b.any? then emit "} else {"; @fn.lines.concat(b) end
      emit "}"
      used ? V.new(r, t) : x.type == :never && y.type == :never ? V.new("0", :never) : NIL
    end

    # A branch that cannot be compiled does not stop the page: a request that comes to it is answered by Rails, from the
    # start. `left` keeps the reasons for `bor check`.
    attr_reader :left
    def or_rails(node)
      return yield if @fn.kind == :middleware || node.nil?
      depth, vars = @fn.depth, @fn.vars.dup
      begin
        yield
      rescue Blocked, Refused
        raise
      rescue Unsupported, NoMethodError, TypeError, ArgumentError, NameError, KeyError, SystemStackError => e
        raise if e.is_a?(StaticReturn)
        @pending = nil
        @fn.lines.clear
        @fn.depth, @fn.vars = depth, vars
        why = e.is_a?(Unsupported) ? "#{e.message.gsub(/\s+/, " ")[0, 120]} (#{e.at || @fn.file})" : "a fault in the compiler: #{e.class} #{e.message.lines.first.to_s.strip[0, 80]} #{e.backtrace.grep(/compiler/)[0].to_s[/\w+\.rb:\d+/]}"
        (@left ||= {})[why] = true
        note(:left, why)
        emit "if true { fail cx.rt.elsewhere(#{q(why)}) }"
        V.new("0", :never, e.is_a?(StandardError) ? e : Unsupported.new(why))
      end
    end

    # HTML on one side and a plain word of the source on the other: the word is made HTML too.
    def blend(a, b)
      return [blend(b, a)[1], blend(b, a)[0]] if bare(b.type) == :safe && a.type == :str && a.lit
      return [a, b] unless bare(a.type) == :safe && b.type == :str && b.lit.is_a?(String)
      h = ERB::Util.html_escape(b.lit).to_s
      [a, V.new(text(h), :safe, h)]
    end
    def on_and_node(n) = both(n, true)
    def on_or_node(n) = both(n, false)
    # `a || b` gives one of them, and looks at b only when it must.
    def both(n, stop_on_false)
      a = settle(expr(n.left))
      # Known here: the other side is taken, or never looked at.
      if a.type == :bool && [true, false].include?(a.lit) then return a.lit == stop_on_false ? settle(expr(n.right)) : a end
      return a if a.type == :nil && stop_on_false
      @fn.depth += 1
      code, b = lines { or_rails(n.right) { settle(expr(n.right)) } }
      b = V.new("0", :never) if b.lit.is_a?(StandardError)
      @fn.depth -= 1
      a, b = blend(a, b)
      # `found || {}`: the empty hash written out stands for an empty one of the kind the left side is, made in
      # its own arm. (Taken as a hash only the compiler holds, it asked the left side to be one too.)
      if !stop_on_false && b.type == :options && b.lit.is_a?(Hash) && b.lit.empty? && respond_to?(:hash_new, true) && (ht = opt?(a.type) ? a.type[1] : a.type).is_a?(Array) && ht[0] == :hash
        @fn.depth += 1
        more, b = lines { hash_new(ht[1], ht[2]) }
        @fn.depth -= 1
        code.concat(more)
      end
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
        if ta == a.type then emit "#{r} = #{coerce(a, t).code}" else there_as(a, t, r) end
      end
      emit "}"
      V.new(r, t)
    end

    # What is in `a`, when there is something, made to fit and put into `r`: also where that takes lines of its own.
    def there_as(a, t, r)
      x = tmp
      emit "if #{a.code} is .Some(#{x}) {"
      emit "#{r} = #{coerce(V.new(x, a.type[1]), t).code}"
      emit "}"
    end

    # Which of the errors compiled code raises a `rescue` takes. One that only other code raises is never met here.
    RAISED = { NotFound: "ActiveRecord::RecordNotFound", RecordInvalid: "ActiveRecord::RecordInvalid", ParameterMissing: "ActionController::ParameterMissing", BadRequest: "ActionController::BadRequest",
               NoMethod: "NoMethodError", InvalidToken: "ActionController::InvalidAuthenticityToken", UnknownFormat: "ActionController::UnknownFormat", Database: "ActiveRecord::StatementInvalid", Stale: "ActiveRecord::StaleObjectError" }
    def on_begin_node(n)
      return body(n.statements) unless n.rescue_clause || n.ensure_clause || n.else_clause
      nope("ensure", n) if n.ensure_clause
      nope("else after rescue", n) if n.else_clause
      @fn.depth += 1
      a, x = lines { settle(body(n.statements)) }
      arms = []
      c = n.rescue_clause
      while c
        nope("rescue => #{c.reference.slice}", c) if c.reference
        kinds = c.exceptions.empty? ? [StandardError] : c.exceptions.flat_map { |e| rescued(e, c) }
        code, y = lines { settle(body(c.statements)) }
        arms << [RAISED.select { |_, k| kinds.any? { Object.const_get(k) <= _1 } }.keys, code, y]
        c = c.subsequent
      end
      @fn.depth -= 1
      vals = [x, *arms.map { _1[2] }]
      t = vals.map(&:type).reduce { |p, q| join(p, q) }
      r = nil
      unless %i[nil never].include?(t)
        r = tmp
        emit "let #{r}: #{blood(t)} = #{zero(t)}"
      end
      emit "try {"
      @fn.lines.concat(a)
      emit "#{r} = #{coerce(x, t).code}" if r && x.type != :never
      emit "} catch { rt.Raise { .. } => {"
      first = true
      arms.each do |errs, code, y|
        next if errs.empty?
        emit "#{"} else " unless first}if #{errs.map { "cx.rt.err is .#{_1}" }.join(" || ")} {"
        emit "cx.rt.err = .None"
        @fn.lines.concat(code)
        emit "#{r} = #{coerce(y, t).code}" if r && y.type != :never
        first = false
      end
      emit(first ? "fail rt.Raise {}" : "} else { fail rt.Raise {} }")
      emit "} }"
      r ? V.new(r, t) : t == :never ? V.new("0", :never) : NIL
    end
    def on_return_node(n)
      v = n.arguments ? settle(expr(n.arguments.arguments[0])) : NIL
      give(v)
      V.new("0", :never)
    end
    def give(v)
      # A hash the source spells out, given back: as one the program holds (or refused), never as nothing.
      v = real(v) if v.type == :options
      return leave(@fn.ret, v) if @fn.ret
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
        @fn.params = args
        args.each { |k, t| @fn.vars[k] = V.new("v_#{k}", @types[[:var, key, k]] || t) unless k == :self }
        last = block.call
        flush
        give(settle(last)) unless last.type == :never
        t = @types[[:ret, key]]
        t = :nil if t.nil? || t == :never
        head = "fn #{name}(#{["mut cx: Cx", *args.map { |k, ty| "#{k == :self ? "me" : "v_#{k}"}: #{blood(ty)}" }].join(", ")}) -> #{blood(t)} needs { #{NEEDS} } fails { rt.Raise } {"
        # One learned to be of a wider kind, also where the line that taught it was given up again.
        args.each { |k, ty| t = @types[[:var, key, k]]; @fn.hoisted[k] ||= t if k != :self && t && t != ty }
        lets = @fn.hoisted.map { |k, ty| "let v_#{k}: #{blood(ty)} = #{zero(ty)}" }
        copies = [] # a parameter that is assigned to again needs a name of its own
        (@fn.hoisted.keys & args.keys).each do |k|
          lets.reject! { _1.start_with?("let v_#{k}:") }
          code = "v_#{k}"
          # (what the wider kind takes to make, a list copied into one of more kinds, stands before the new name)
          if (t = @types[[:var, key, k]]) && t != args[k]
            made, = lines { code = coerce(V.new("v_#{k}", args[k]), t).code }
            copies.concat(made)
          end
          copies << "let v_#{k}: #{blood(@types[[:var, key, k]] || args[k])} = #{code}"
        end
        # (a name emptied where its block or method begins: with the kind it has in the end, if it is still a name here)
        body = @fn.lines.filter_map { |l| l.is_a?(String) && l.start_with?("\0empty ") ? ((ty = @fn.hoisted[l[7..].to_sym]) && !args.key?(l[7..].to_sym) ? "v_#{l[7..]} = #{zero(ty)}" : nil) : l }
        @fns[key] = [head, *("cx.rt.deeper()?" if @comes_back&.[](key)), *copies, *lets, *body, (last.type == :never ? "fail rt.Raise {}" : nil), "}"].compact
        @fn, @pending = outer, held
      end
      name
    end
    NEEDS = "rt.Sqlite, crypt.Ssl, std.sys.Clock"
    def ret(key) = (t = @types[[:ret, key]]; t.nil? || t == :never ? :nil : t)

    # A method the app wrote. Compiled once for each set of argument types; what is left out gets its default inside.
    def call_def(d, me, args, node, kind:, mod:, cls: @fn.raw_cls, named: {})
      ps = d.node.parameters
      nope("a method with these parameters (#{ps.slice})", node) if ps && (ps.rest || ps.keyword_rest || ps.block || ps.posts.any?)
      req = (ps&.requireds || []).map(&:name)
      opt = ps&.optionals || []
      keys = ps&.keywords || []
      vals = args.map { settle(_1) }
      nope("wrong number of arguments for #{d.node.name} (given #{vals.size}, expected #{req.size})", node) if vals.size < req.size || vals.size > req.size + opt.size
      given = (req + opt.map(&:name)).zip(vals).to_h.compact
      keys.each { |k| given[k.name] = settle(named.fetch(k.name)) if named.key?(k.name) }
      (keys.grep(Prism::RequiredKeywordParameterNode).map(&:name) - given.keys).each { nope("missing keyword #{_1}", node) }
      types = given.transform_values(&:type)
      types = { self: me.type }.merge(types) if me
      where = @fn
      lits = literals_for(d, given)
      # A macro writes many methods at one place of the source: the name tells them apart.
      key = shared_key([:def, d.file, d.node.location.start_line, d.node.location.start_column, d.node.respond_to?(:name) ? d.node.name : nil, kind, kind == :view ? where.format : nil, types, lits], cls, where.raw_action)
      nm = "m_#{File.basename(d.file, ".rb").gsub(/\W+/, "_")}_#{d.node.name.to_s.gsub("?", "_q").gsub("!", "_x").gsub("=", "_set").gsub(/\W+/, "_at")}_#{fn_id(key)}"
      function(key, nm, args: types, file: d.file, cls:, mod:, kind:, action: where.raw_action, format: kind == :view || kind == :controller ? where.format : nil, me: me && V.new("me", me.type)) do
        lits.each { |k, l| @fn.vars[k] = V.new(@fn.vars[k].code, @fn.vars[k].type, l) }
        (opt + keys.grep(Prism::OptionalKeywordParameterNode)).each { |o| next if types.key?(o.name); v = expr(o.value); v = v.type == :options ? real(v) : settle(v); x = var(o.name, v.type); emit "#{x.code} = #{coerce(v, x.type).code}"; (@fn.vars[o.name] = V.new(x.code, x.type, v.lit)) if x.type == v.type && [Symbol, Integer, TrueClass, FalseClass].any? { v.lit.is_a?(_1) } && !v.parts && !given_deep(d.node).include?(o.name) }
        inner = d.node.body
        body(inner)
      end
      filled_by(key, d.node, given, node)
      given = handed(key, d.node, given)
      code = "#{nm}(#{["mut cx", *(me ? [me.code] : []), *given.values.map(&:code)].join(", ")})?"
      t = ret(key)
      if t == :nil then emit "let _ = #{code}"; return NIL end
      hold(code, t)
    end
    # A method called with a symbol, a number or true written in the code is compiled for that value, up to eight of them:
    # what hangs on it can then be worked out here. Not for a parameter the method gives another value.
    def literals_for(d, given)
      lits = given.filter_map { |k, v| [k, v.lit] if v.type != :nil && !opt?(v.type) && (v.lit.is_a?(Symbol) || v.lit.is_a?(Integer) || v.lit == true || v.lit == false || (v.lit.is_a?(String) && v.type == :str && rendered?(d.node, k)) || (v.type.is_a?(Array) && v.type[0] == :inst && !v.lit.nil? && @known&.key?(v.lit))) }.to_h
      return lits if lits.empty?
      # Given another value further down, it is known up to there (settings.rb); in a loop, a block or a branch, not at all.
      lits = lits.except(*given_deep(d.node))
      seen = (@literal_calls ||= {}.compare_by_identity)[d.node] ||= {}
      seen.key?(lits) || seen.size < 8 ? (seen[lits] = true; lits) : {}
    end
    # A parameter that names the template: `def show_or(template) = render(template)`.
    def rendered?(node, name)
      ((@rendered ||= {}.compare_by_identity)[node] ||= begin
        l = []
        w = ->(n) { l << n.arguments.arguments[0].name if n.is_a?(Prism::CallNode) && n.name == :render && n.receiver.nil? && n.arguments&.arguments&.first.is_a?(Prism::LocalVariableReadNode); n.compact_child_nodes.each(&w) }
        w[node]
        l
      end).include?(name)
    end
    def given_deep(node)
      (@reassigned ||= {}.compare_by_identity)[node] ||= begin
        l = []
        w = lambda do |n, deep|
          l << n.name if n.respond_to?(:name) && n.class.name.include?("LocalVariable") && !n.is_a?(Prism::LocalVariableReadNode) && (deep || !n.is_a?(Prism::LocalVariableWriteNode))
          # What a condition asks is always looked at.
          if !deep && (n.is_a?(Prism::IfNode) || n.is_a?(Prism::UnlessNode))
            n.compact_child_nodes.each { w[_1, !_1.equal?(n.predicate)] }
            next
          end
          deep ||= [Prism::BlockNode, Prism::LambdaNode, Prism::WhileNode, Prism::UntilNode, Prism::ForNode, Prism::IfNode, Prism::UnlessNode, Prism::CaseNode, Prism::CaseMatchNode, Prism::BeginNode, Prism::AndNode, Prism::OrNode, Prism::RescueModifierNode, Prism::MultiWriteNode].any? { n.is_a?(_1) }
          n.compact_child_nodes.each { w[_1, deep] }
        end
        w[node, false]
        l
      end
    end
    # Positional arguments and the named ones, as values.
    def arguments(args)
      nope("a splat argument", args.grep(Prism::SplatNode)[0]) if args.any?(Prism::SplatNode)
      return [args.map { expr(_1) }, {}] unless args.last.is_a?(Prism::KeywordHashNode)
      [args[0..-2].map { expr(_1) }, expr(args.last).lit]
    end
    def fn_id(key) = (@ids ||= {})[key] ||= @ids.size

    def on_call_node(n, used: true)
      args = n.arguments&.arguments || []
      return safe_call(n, used) if n.safe_navigation?
      if n.receiver.nil? || n.receiver.is_a?(Prism::SelfNode)
        r = free_call(n, args, used) and return r
        nope "`#{n.name}`", n
      end
      return V.new("!(#{truth(expr(n.receiver))})", :bool) if n.name == :!
      me = expr(n.receiver)
      return nil_query(me) if n.name == :nil?
      typed_call(me, n, args, used) or (me.type == :nil && !nil.respond_to?(n.name) ? need(me, n.name) : nope("`#{n.name}` on #{show(me.type)}", n))
    end

    # ---------- constants: the app has run once, so their values are known ----------

    def on_constant_read_node(n) = constant(@app.const(n.name.to_s, @fn.mod), n)
    def on_constant_path_node(n) = constant(@app.const(n.slice.delete_prefix("::"), n.slice.start_with?("::") ? nil : @fn.mod), n)
    def constant(x, n)
      return V.new(nil, [:class, x]) if x.is_a?(Module)
      nope("the constant #{n.slice}", n) if x.nil?
      name = n.slice.delete_prefix("::")
      owner = name.include?("::") ? @app.const(name.rpartition("::")[0], @fn.mod) : @fn.mod
      nope("the constant #{name}, whose value may change where the app is served", n) if @app.varies?(name.rpartition("::")[2], owner)
      from_ruby(x) || nope("the constant #{n.slice} (#{x.class})", n)
    end
    # A Ruby object the build knows, as a value of the program.
    def from_ruby(x)
      case x
      when nil then NIL
      when true, false then V.new(x.to_s, :bool, x)
      when Integer then V.new(x.negative? ? "(0 - #{-x})" : x.to_s, :int, x)
      when Float then V.new(x.to_s, :float, x)
      when ActiveSupport::SafeBuffer then V.new(text(x.to_str), :safe, x.to_str)
      when String then V.new(text(x), :str, x)
      when Symbol then V.new(text(x), :sym, x)
      when ActiveSupport::Duration then V.new((x.to_f * 1_000_000).round.to_s, :span, x)
      when Range then x.begin.is_a?(Integer) && x.end.is_a?(Integer) ? V.new(nil, :range, nil, [from_ruby(x.begin), from_ruby(x.exclude_end? ? x.end - 1 : x.end)]) : nil
      when Hash then vs = x.transform_values { from_ruby(_1) }; vs.values.all? ? V.new(nil, :options, vs) : nil
      when Array
        vs = x.map { from_ruby(_1) }
        vs.all? ? list_of(vs, x) : nil
      end
    end
    def list_of(vs, lit = nil)
      return V.new("0u32", [:arr, :nil], []) if vs.empty?
      t = begin; vs.map(&:type).reduce { |a, b| join(a, b) }; rescue Unsupported; :mixed; end
      # Not written out unless somebody needs it as a value.
      V.new(nil, [:arr, t], lit, [:list, vs])
    end

    def nil_query(me) = V.new(opt?(me.type) ? "!(#{me.code}.is_some())" : (me.type == :nil).to_s, :bool)
    def safe_call(n, used)
      me = settle(expr(n.receiver))
      return NIL if me.type == :nil
      return typed_call(me, n, n.arguments&.arguments || [], used) || nope("`#{n.name}`", n) unless opt?(me.type)
      t = tmp
      code, v = lines { or_rails(n) { settle(typed_call(V.new(t, me.type[1]), n, n.arguments&.arguments || [], used) || nope("`#{n.name}`", n)) } }
      # `x&.m` where m gives a hash the source spells out: it has to be a value of the program here, since it is
      # there only where x is. (Left as a hash only the compiler holds, it could not be put in its place.)
      if v.type == :options && respond_to?(:real, true)
        more, v = lines { real(v) }
        code.concat(more)
      end
      if v.type == :never
        emit "if #{me.code} is .Some(#{t}) {"
        @fn.lines.concat(code)
        emit "}"
        return NIL
      end
      r = opt(v.type)
      out = tmp
      emit "let #{out}: #{blood(r)} = #{zero(r)}" unless r == :nil
      emit "if #{me.code} is .Some(#{t}) {"
      @fn.lines.concat(code)
      emit "#{out} = #{coerce(v, r).code}" unless r == :nil
      emit "}"
      r == :nil ? NIL : V.new(out, r)
    end

    BINARY = %i[+ - * / % < > <= >= == !=]
    def typed_call(me, n, args, used)
      return required_call(me, n, args, used) if me.type.is_a?(Array) && me.type[0] == :required
      return binary(me, n.name, expr(args[0]), n) if BINARY.include?(n.name) && args.size == 1
      if %i[present? blank?].include?(n.name)
        b = blank(settle(me))
        return V.new(n.name == :blank? ? b : "!(#{b})", :bool)
      end
      # What nil itself answers to.
      if opt?(me.type) || me.type == :nil
        case n.name
        when :to_s then me = V.new(nil, :str, nil, [me]); return args.empty? ? me : nil
        when :to_i then return from_ruby(0) if me.type == :nil; return(me.type[1] == :str ? hold("(match #{me.code} { .Some(x) => cx.rt.text_int(x, 10)?, .None => 0 })", :int) : V.new("(#{me.code} ?? 0)", :int)) if %i[str int].include?(me.type[1]) && args.empty?
          return hold("(match #{me.code} { .Some(x) => cx.rt.float_whole(x)?, .None => 0 })", :int) if me.type[1] == :float && args.empty?

        when :presence then v = settle(me); return hold("(if #{blank(v)} { .None } else { #{v.code} })", v.type) unless v.type == :nil
        end
      end
      return presence(me) if n.name == :presence
      me = need(me, n.name)
      kind = me.type.is_a?(Array) ? me.type[0] : me.type
      m = kind == :safe ? :str_call : :"#{kind}_call"
      respond_to?(m, true) ? send(m, me, n, args, used) : nil
    end

    def presence(me)
      me = settle(me)
      me = held(me) if opt?(me.type)
      hold("(if #{blank(me)} { Option<#{blood(bare(me.type))}>.None } else { #{opt?(me.type) ? me.code : ".Some(#{me.code})"} })", opt(me.type))
    end
    # Kinds of value that are kept as numbers but read as text.
    def to_text(v)
      return v unless v.type.is_a?(Array) && v.type[0] == :enum
      e = @app.enum(v.type[1], v.type[2])
      hold("(match #{v.code} { #{e.map { |k, i| "#{i} => #{text(k)}" }.join(", ")}, _ => #{text("")} })", :str)
    end
    def enum_call(me, n, args, used) = typed_call(to_text(me), n, args, used)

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
      # Not known yet (a method that calls itself, on the first pass): the next pass knows.
      return V.new("0", :never) if a.type == :never || b.type == :never
      a, b = to_text(a), to_text(b)
      a, b = need(a, op), need(b, :coerce)
      return V.new("0", :never) if a.type == :never || b.type == :never
      case [a.type, b.type]
      when %i[int int]
        case op
        when :+, :-, :* then hold("cx.rt.#{{ :+ => :iadd, :- => :isub, :* => :imul }[op]}(#{a.code}, #{b.code})?", :int)
        when :/, :%
          unless b.lit && b.lit != 0
            b = hold(b.code, :int)
            emit "if #{b.code} == 0 { fail cx.rt.elsewhere(\"a division by zero\") }"
          end
          V.new(op == :/ ? "rt.floor_div(#{a.code}, #{b.code})" : "rt.modulo(#{a.code}, #{b.code})", :int)
        else V.new("(#{a.code} #{op} #{b.code})", :bool) end
      when %i[float float], %i[int float], %i[float int]
        x, y = coerce(a, :float).code, coerce(b, :float).code
        V.new("(#{x} #{op} #{y})", %i[+ - * / %].include?(op) ? :float : :bool)
      when %i[time span] then V.new("(#{a.code} #{op} #{b.code})", :time)
      when %i[float span], %i[span float], %i[int span], %i[span int]
        # A length of time beside a number counts in seconds.
        x, y = [a, b].map { |v| v.type == :span ? "(#{hold(v.code, :span).code}.to_f64() / 1000000.0)" : coerce(v, :float).code }
        # So many seconds by a length of time are so many times that length: a number again.
        next_to = op == :/ && a.type == :float
        %i[< > <= >=].include?(op) || next_to ? V.new("(#{x} #{op} #{y})", next_to ? :float : :bool) : nil
      when %i[time time] then op == :- ? V.new("((#{a.code} - #{b.code}).to_f64() / 1000000.0)", :float) : %i[< > <= >=].include?(op) ? V.new("(#{a.code} #{op} #{b.code})", :bool) : nil
      when %i[str str], %i[safe safe], %i[str safe]
        op == :+ ? V.new(nil, a.type == b.type ? a.type : :str, nil, [a, b]) : nil
      end || nope("`#{op}` between #{show(a.type)} and #{show(b.type)}", n)
    end
    def equal(a, b, no)
      a = V.new("(match #{a.code} { .Some(x) => Option<rt.S>.Some(#{enum_value("x", a.type[1])}), .None => Option<rt.S>.None })", [:opt, :str]) if opt?(a.type) && a.type[1].is_a?(Array) && a.type[1][0] == :enum
      # Not a day or a moment, which is the same by its number: as a text it would never be one that may be nil.
      a, b = [a, b].map { |v| %i[date time moment].include?(bare(v.type)) ? settle(v) : to_text(v) }
      a, b = [a, b].map { |v| v.type == :sym ? V.new(v.code, :never_sym) : v } if [a.type, b.type].map { bare(_1) }.sort_by(&:to_s) == %i[str sym]
      c = if a.type == :nil || b.type == :nil then nil_query(a.type == :nil ? b : a).code
          elsif bare(a.type) != bare(b.type) && ![a.type, b.type].map { bare(_1) }.all? { %i[str safe].include?(_1) } then "false"
          elsif !opt?(a.type) && !opt?(b.type) then same(a.code, b.code, a.type)
          else
            x, y = coerce(a, opt(a.type)).code, coerce(b, opt(b.type)).code
            "(match (#{x}, #{y}) { (.Some(x), .Some(y)) => #{same("x", "y", bare(a.type))}, (.None, .None) => true, _ => false })"
          end
      V.new(no ? "!(#{c})" : c, :bool)
    end
    def enum_value(x, t) = "(match #{x} { #{@app.enum(t[1], t[2]).map { |k, i| "#{i} => #{text(k)}" }.join(", ")}, _ => #{text("")} })"
    def same(a, b, t) = %i[str safe sym].include?(t) ? "cx.rt.same(#{a}, #{b})" : t.is_a?(Array) && t[0] == :obj ? "(#{a} == #{b} || (#{pool(t[1])}[#{a}.to_u64()].c_id == #{pool(t[1])}[#{b}.to_u64()].c_id && #{pool(t[1])}[#{a}.to_u64()].c_id.is_some()))" : "(#{a} == #{b})"

    # ---------- built-in types ----------

    # What these are given changes what they answer: with more than is read here they are refused, not half done.
    ALONE = %i[length size empty? to_f strip downcase upcase capitalize humanize html_safe to_sym zero? positive? negative? even? odd?].freeze
    def str_call(me, n, args, _used)
      nope("`#{n.name}` with what it is given", n) if args.any? && ALONE.include?(n.name) || args.size > 1 && n.name == :split
      # What comes after something that always raises is never reached, but it still has to be a text.
      arg = ->(i) { v = need(expr(args[i]), n.name); next V.new(zero(:str), :str) if v.type == :never; nope("#{n.name}(#{show(v.type)}) on a text", n) if %i[start_with? end_with? include?].include?(n.name) && !%i[str safe sym].include?(v.type); v }
      case n.name
      # Markup as a text by to_s is itself; by to_str it is a plain text, which a page escapes.
      when :to_str then return V.new(me.code, me.type == :safe ? :str : me.type, me.lit, me.parts)
      when :to_s then return V.new(me.code, me.type, me.lit, me.parts)
      when :html_safe then return V.new(me.code, :safe, me.lit, me.parts)
      when :to_sym then return V.new(settle(me).code, :sym, me.lit&.to_sym)
      end
      me = settle(me)
      case n.name
      when :length, :size then V.new("cx.rt.chars(#{me.code})", :int)
      when :empty? then V.new("(#{me.code}.len() == 0)", :bool)
      when :to_i
        base = args[0] ? expr(args[0]).lit : 10
        nope("to_i with a base that is worked out", n) unless base.is_a?(Integer) && base.between?(2, 36)
        hold("cx.rt.text_int(#{me.code}, #{base})?", :int)
      when :to_f then V.new("(cx.rt.cast_float(#{me.code}) ?? 0.0)", :float)
      when :strip then hold("cx.rt.strip(#{me.code})", :str)
      when :downcase, :upcase, :capitalize then hold("cx.rt.#{n.name}(#{me.code})?", :str)
      when :humanize then hold("cx.rt.humanize(#{me.code})?", :str)
      when :truncate
        nope("truncate with options", n) if args.size > 1
        hold("cx.rt.truncate(#{me.code}, #{arg[0].code})", :str)
      when :start_with?, :end_with?, :include?
        nope("more than one argument", n) if args.size > 1
        V.new("cx.rt.#{n.name.to_s.chomp("?")}(#{me.code}, #{arg[0].code})", :bool)
      when :split
        list = hold("#{arrays(:str)}_new([])", [:arr, :str])
        emit args.empty? ? "split_words(mut cx, #{me.code}, #{list.code})" : "split_on(mut cx, #{me.code}, #{arg[0].code}, #{list.code})"
        list
      end
    end
    alias sym_call str_call
    def int_call(me, n, args, _used)
      case n.name
      when :to_s
        return V.new(nil, :str, nil, [me]) if args.empty?
        base = expr(args[0]).lit
        nope("to_s with a base that is worked out", n) unless base.is_a?(Integer) && base.between?(2, 36)
        hold("cx.rt.int_text(#{me.code}, #{base})", :str)
      when :to_i, :to_int then me
      # To so many places after the point, a whole number is what it is.
      when :round, :floor, :ceil, :truncate then args.empty? || (args.size == 1 && args[0].is_a?(Prism::IntegerNode) && args[0].value >= 0) ? me : nil
      when :to_f then V.new("#{me.lit ? "#{me.lit}i64" : me.code}.to_f64()", :float)
      when :zero? then V.new("(#{me.code} == 0)", :bool)
      when :positive? then V.new("(#{me.code} > 0)", :bool)
      when :negative? then V.new("(#{me.code} < 0)", :bool)
      when :even? then V.new("(#{me.code} % 2 == 0)", :bool)
      when :odd? then V.new("(#{me.code} % 2 != 0)", :bool)
      when :clamp
        a, b = args.size == 1 ? expr(args[0]).then { |r| r.type == :range || (r.type == :bounds && r.lit.nil?) ? r.parts : nope("clamp to #{show(r.type)}", n) } : args.map { |x| v = settle(expr(x)); v.type == :nil ? v : need(v, :clamp) }
        nope("clamp between #{show(a.type)} and #{show(b.type)}", n) unless [a, b].all? { |v| %i[int nil].include?(v.type) }
        v = hold(me.code, :int)
        v = hold("std.num.max(#{v.code}, #{a.code})", :int) unless a.type == :nil
        v = hold("std.num.min(#{v.code}, #{b.code})", :int) unless b.type == :nil
        v
      when :day, :days, :hour, :hours, :minute, :minutes, :second, :seconds, :week, :weeks
        k = { "day" => 86_400, "hour" => 3600, "minute" => 60, "second" => 1, "week" => 604_800 }[n.name.to_s.chomp("s")]
        V.new("(#{me.code} * #{k * 1_000_000})", :span)
      end
    end
    def span_call(me, n, _args, _used)
      case n.name
      when :ago then V.new("(cx.rt.now - #{me.code})", :time)
      when :from_now then V.new("(cx.rt.now + #{me.code})", :time)
      end
    end
    def float_call(me, n, args, _used)
      case n.name
      when :ceil, :floor, :round then args.empty? ? V.new("std.f64.#{n.name}(#{me.code}).to_i64()", :int) : nil
      when :to_i then hold("cx.rt.float_whole(#{me.code})?", :int)
      when :to_f then me
      end
    end
    def time_call(me, n, args, _used)
      case n.name
      when :strftime
        f = expr(args[0]).lit or nope("strftime with a computed format", n)
        clock(me, f, n)
      when :iso8601 then args.empty? ? clock(me, "%Y-%m-%dT%H:%M:%SZ", n) : nil
      when :to_fs then clock(me, { short: "%d %b %H:%M", long: "%B %d, %Y %H:%M", db: "%Y-%m-%d %H:%M:%S", number: "%Y%m%d%H%M%S" }[expr(args[0]).lit&.to_sym] || nope("to_fs(#{args[0].slice})", n), n)
      when :to_date then V.new("rt.floor_div(#{me.code}, 86_400_000_000)", :date)
      when :year, :month, :day, :hour then V.new("rt.civil(#{me.code}).#{{ year: "y", month: "m", day: "d", hour: "h" }[n.name]}", :int)
      when :past? then V.new("(#{me.code} < cx.rt.now)", :bool)
      when :future? then V.new("(#{me.code} > cx.rt.now)", :bool)
      when :utc, :in_time_zone then args.empty? ? me : nil
      when :to_s then hold("cx.rt.time_str(#{me.code})", :str)
      end
    end
    def date_call(me, n, args, _used)
      at = V.new("(#{me.code} * 86_400_000_000)", :time)
      case n.name
      when :strftime then clock(at, expr(args[0]).lit || nope("strftime with a computed format", n), n)
      when :to_fs then clock(at, { short: "%d %b", long: "%B %d, %Y", db: "%Y-%m-%d", number: "%Y%m%d" }[expr(args[0]).lit&.to_sym] || nope("to_fs(#{args[0].slice})", n), n)
      when :iso8601, :to_s then clock(at, "%Y-%m-%d", n)
      when :year, :month, :day then time_call(at, n, args, true)
      end
    end
    def range_call(me, n, args, used)
      a, b = me.parts
      case n.name
      when :each, :map, :to_a
        list = hold("#{arrays(:int)}_new([])", [:arr, :int])
        i = tmp
        emit "let #{i}: i64 = #{a.code}"
        emit "let n#{i}: i64 = #{b.code}"
        emit "while #{i} <= n#{i} { #{slot(arrays(:int), list)}.push(#{i})\n#{i} += 1 }"
        n.name == :to_a ? list : arr_call(list, n, args, used)
      when :include?, :cover?, :===, :member?
        x = need(expr(args[0]), n.name)
        return V.new("false", :bool) unless x.type == :int
        x = hold(x.code, :int)
        V.new("(#{x.code} >= #{a.code} && #{x.code} <= #{b.code})", :bool)
      end
    end
    # A hash of the source, asked by a key: the answers are known, so it is a list of comparisons.
    def options_call(me, n, args, _used)
      case n.name
      when :[], :fetch
        k = settle(expr(args[0]))
        return me.lit[k.lit] || NIL if k.lit && me.lit.key?(k.lit)
        k = to_text(need(k, :[])) # nil finds nothing, but asks for nothing either
        t = me.lit.values.map(&:type).reduce { |a, b| join(a, b) } or return NIL
        r = tmp
        emit "let #{r}: #{blood(opt(t))} = .None"
        me.lit.each { |key, v| emit "#{"else " if key != me.lit.keys.first}if #{k.type == :int ? "#{k.code} == #{key}" : "cx.rt.same(#{k.code}, #{text(key)})"} { #{r} = #{coerce(settle(v), opt(t)).code} }" }
        emit "else { fail cx.rt.raise(.Error, \"key not found\") }" if n.name == :fetch && args.size == 1
        V.new(r, opt(t))
      end
    end
    def bool_call(me, n, _args, _used) = n.name == :to_s ? V.new(nil, :str, nil, [me]) : nil

    def arr_call(me, n, args, used)
      return me.lit&.include?(expr(args[0]).lit) ? from_ruby(true) : in_list(me, expr(args[0])) if n.name == :include? && me.parts
      sure = me.parts && me.parts[1].any?
      me = settle(me)
      return NIL if me.type[1] == :nil
      t = me.type[1]
      pool = arrays(t)
      me = hold(me.code, me.type) unless me.code.match?(/\A\w+\z/)
      len = "#{slot(pool, me)}.len()"
      return rows_block(pool, me, t, n, used) if n.block && %i[select filter reject any? all? none? find detect count sum].include?(n.name)
      case n.name
      when :length, :size, :count then args.empty? && !n.block ? V.new("#{len}.to_i64()", :int) : nil
      when :pack
        # [9731, 233].pack("U*"): the text of those code points. Only that way of packing, and only whole numbers.
        return nil unless args.size == 1 && expr(args[0]).lit == "U*" && t == :int && !n.block
        at, i = tmp, tmp
        emit "let #{at} = cx.rt.begin()"
        emit "for #{i} in 0..#{len} { cx.rt.push_point(#{slot(pool, me)}[#{i}])? }"
        return hold("cx.rt.done(#{at})", :str)
      when :empty?, :none? then V.new("(#{len} == 0)", :bool)
      when :any? then n.block ? nil : V.new("(#{len} > 0)", :bool)
      when :first then V.new("(if #{len} > 0 { Option<#{blood(t)}>.Some(#{slot(pool, me)}[0]) } else { Option<#{blood(t)}>.None })", opt(t))
      when :last then V.new("(if #{len} > 0 { Option<#{blood(t)}>.Some(#{slot(pool, me)}[#{len} - 1]) } else { Option<#{blood(t)}>.None })", opt(t))
      when :max, :min
        nope("#{n.name} of #{show(t)}", n) unless %i[int float time].include?(t)
        i, r = tmp, tmp
        emit "let #{r}: #{blood(opt(t))} = .None"
        emit "for #{i} in 0..#{len} { let x = #{slot(pool, me)}[#{i}]"
        emit "if #{r} is .Some(m) { if x #{n.name == :max ? ">" : "<"} m { #{r} = .Some(x) } } else { #{r} = .Some(x) } }"
        sure ? V.new("(#{r} ?? #{zero(t)})", t) : V.new(r, opt(t))
      when :join
        sep = args[0] ? settle(expr(args[0])) : from_ruby("")
        at, i = tmp, tmp
        emit "let #{at} = cx.rt.begin()"
        emit "for #{i} in 0..#{len} { if #{i} > 0 { cx.rt.add(#{sep.code}) }"
        emit "let x = #{slot(pool, me)}[#{i}]"
        add_text(V.new("x", t))
        emit "}"
        hold("cx.rt.done(#{at})", :str)
      when :include?
        x = settle(expr(args[0]))
        i, r = tmp, tmp
        emit "let #{r} = false"
        emit "for #{i} in 0..#{len} { let x = #{slot(pool, me)}[#{i}]"
        emit "if #{equal(V.new("x", t), x, false).code} { #{r} = true } }"
        V.new(r, :bool)
      when :to_a then me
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

    def in_list(list, x)
      x = settle(x)
      V.new("(#{list.parts[1].map { equal(settle(_1), x, false).code }.join(" || ")})", :bool)
    end
    # Methods that ask a block about each element.
    def rows_block(pool, me, t, n, _used)
      name = n.name
      r = tmp
      case name
      when :any?, :none?, :all? then emit "let #{r} = #{name != :any?}"
      when :count then emit "let #{r}: i64 = 0"
      when :find, :detect then emit "let #{r}: #{blood(opt(t))} = .None"
      when :select, :filter, :reject then emit "let #{r} = #{pool}_new([])"
      when :sum
        out = nil
        code, = lines { each(pool, me, t, n.block) { |v| out = need(v, :+); emit "#{r} = #{out.type == :int ? "cx.rt.iadd(#{r}, #{out.code})?" : "#{r} + #{out.code}"}" } }
        emit "let #{r}: #{blood(out.type)} = #{zero(out.type)}"
        @fn.lines.concat(code)
        return V.new(r, out.type)
      end
      each(pool, me, t, n.block) do |v, x|
        c = truth(settle(v))
        case name
        when :any? then emit "if #{c} { #{r} = true\nbreak }"
        when :none? then emit "if #{c} { #{r} = false\nbreak }"
        when :all? then emit "if !(#{c}) { #{r} = false\nbreak }"
        when :count then emit "if #{c} { #{r} += 1 }"
        when :find, :detect then emit "if #{c} { #{r} = .Some(#{x})\nbreak }"
        when :select, :filter then emit "if #{c} { #{pool}[#{r}.to_u64()].push(#{x}) }"
        when :reject then emit "if !(#{c}) { #{pool}[#{r}.to_u64()].push(#{x}) }"
        end
      end
      V.new(r, { any?: :bool, none?: :bool, all?: :bool, count: :int }[name] || (%i[find detect].include?(name) ? opt(t) : [:arr, t]))
    end

    # Blocks are written out where they are called: no closure, no call (blocks.rb).
    def each(pool, me, t, block)
      blk = blk_of(block)
      i, x = tmp, tmp
      inner, = lines { @fn.depth += 1; v = call_block(blk, [V.new(x, t)]); yield v, x if block_given?; @fn.depth -= 1 }
      emit "let #{i}: u64 = 0"
      emit "while #{i} < #{slot(pool, me)}.len() {"
      emit "let #{x} = #{slot(pool, me)}[#{i}]"
      emit "#{i} += 1"
      @fn.lines.concat(inner)
      emit "}"
    end
    # Names a block brings are its own.
    def scope(names, anew: true)
      old = names.keys.to_h { [_1, @fn.vars[_1]] }
      @fn.vars.merge!(names)
      yield
    ensure
      old.each { |k, v| v ? @fn.vars[k] = v : @fn.vars.delete(k) }
    end
  end
end
