require_relative "app"
require_relative "model"

module Bor
  # A compile-time value: `type` is what it is, `code` the Blood expression that reads it.
  # A :const carries the Ruby value itself in `const`.
  V = Struct.new(:type, :code, :const, :extra) do
    def const? = type == :const
    def opt? = type.is_a?(Array) && type[0] == :opt
    def rec? = type.is_a?(Array) && type[0] == :rec
    def base = opt? ? type[1] : type
  end

  # Compiles one route: callbacks, action, template and layout become a single Blood function.
  class RouteCompiler
    BLOOD_TYPE = { int: "i64", str: "str", bool: "bool", dec: "bor.Dec", time: "bor.Time" }.freeze
    ZERO = { int: "0", str: '""', bool: "false", dec: 'bor.Dec { s: "0.0" }', time: 'bor.Time { s: "" }' }.freeze
    # Rails helpers whose output depends only on their arguments and boot-time configuration.
    PURE_HELPERS = %w[Tag Url AssetTag AssetUrl Text Number OutputSafety Sanitize Translation FormTag].map { |n| "ActionView::Helpers::#{n}Helper" }.push("ActionView::RecordIdentifier").freeze
    # Helpers from gems a new Rails app ships with. Their output depends only on arguments and boot-time files.
    GEM_HELPERS = %w[Propshaft::Helper Importmap::ImportmapTagsHelper Turbo::IncludesHelper].freeze
    IMPURE = %i[current_page? link_to_unless_current cycle reset_cycle current_cycle image_submit_tag concat capture csp_meta_tag
                csrf_meta_tags csrf_meta_tag token_tag].freeze

    # A call made by the compiler itself rather than written in the source.
    Call = Struct.new(:name, :arguments, :block, :location, :receiver) do
      def variable_call? = false
      def safe_navigation? = false
    end

    # Why some branches of this route are handed to Rails.
    attr_reader :partial

    def initialize(app, route, index, models)
      @app, @route, @index, @models = app, route, index, models
      @controller = "#{route.controller.camelize}Controller".constantize
      @view = app.view_for(@controller)
      @code, @hoist, @env, @slots, @depth = [], [], {}, 0, 0
      @performed, @sink, @blocks = :no, nil, {}
      @stack, @partial, @known = [], [], {}
      @wrote = false
    end

    def compile
      raise Unsupported, "route has constraints, defaults or an engine" unless @route.segments
      raise Unsupported, "not an ActionController::Base controller" unless @controller < ActionController::Base
      raise Unsupported, "a file in public/ answers first" if @app.public_file?(@route.spec)
      check_controller
      @route.segments.each_with_index { |s, i| line "cx.params.push((#{Bor.str(s[1..])}, cx.segs[#{i}].clone()))" if s.start_with?(":") }
      callbacks
      @current = @route.action
      if @controller.action_methods.include?(@route.action)
        body = @app.method_node(@controller.instance_method(@route.action))
        raise Unsupported.new("action takes arguments", body) if body.parameters
        statements(body.body)
      end
      implicit_render
      flush
      no "every path is handed to Rails" if @performed == :gone
      "/// #{@route.verb} #{@route.spec} (#{@route.controller}##{@route.action})\nfn route_#{@index}(mut cx: bor.Cx) needs { sql.Db, std.sys.Clock, std.sys.Random } fails { bor.Punt, sql.Error } {\n" +
        (@hoist + @code).map { |l| "    #{l}\n" }.join + "}\n"
    end

    private

    def no(message, node = nil) = raise(Unsupported.new(message, node))

    # ---------- controller set-up ----------

    def check_controller
      no "rescue_from handlers" if @controller.rescue_handlers.any?
      @controller._process_action_callbacks.each do |c|
        next if c.kind == :before || inert?(c.filter) || applies?(c) == false
        no "#{c.kind} callback #{c.filter.is_a?(Symbol) ? c.filter : "block"}"
      end
      no "customised process_action" if @app.in_app?(@controller.instance_method(:process_action))
    end

    def callbacks
      @controller._process_action_callbacks.each do |cb|
        next unless cb.kind == :before
        verdict = applies?(cb) or next
        no "conditional callback #{cb.filter}" unless verdict == true
        case cb.filter
        when :verify_authenticity_token
          no "forgery strategy" unless @controller.forgery_protection_origin_check && @controller.per_form_csrf_tokens
          @checks_csrf = true
          line "cx.verify_csrf()?" unless @route.verb == "GET"
        when Symbol
          meth = @controller.instance_method(cb.filter)
          no "callback #{cb.filter} comes from a gem" unless @app.in_app?(meth)
          inline(meth, [])
          halt_check
        when Proc then browser_check(cb.filter)
        else no "callback object #{cb.filter.class}"
        end
      end
    end

    # Callbacks from the gems of a new Rails app that change nothing on a full HTML page: a script
    # check, the renderer for rich text, and the request id Turbo keeps for broadcasts. Requests for
    # a Turbo frame never get this far.
    INERT = %w[action_controller/metal/request_forgery_protection.rb action_text/engine.rb turbo/request_id_tracking.rb].freeze

    def inert?(filter)
      file = (filter.is_a?(Proc) ? filter : @controller.instance_method(filter)).source_location&.first.to_s
      INERT.any? { |f| file.end_with?(f) }
    end

    def applies?(cb)
      ifs, unlesses = cb.instance_variable_get(:@if), cb.instance_variable_get(:@unless)
      test = lambda do |f|
        return :unknown unless f.class.name == "AbstractController::Callbacks::ActionFilter"
        f.instance_variable_get(:@actions).include?(@route.action)
      end
      a, b = ifs.map(&test), unlesses.map(&test)
      return :unknown if (a + b).include?(:unknown)
      a.all? && b.none?
    end

    def browser_check(filter)
      no "a block callback" unless filter.source_location[0].end_with?("action_controller/metal/allow_browser.rb")
      b = filter.binding
      no "custom browser versions" unless b.local_variable_get(:versions) == :modern && b.local_variable_get(:block).source_location[0].end_with?("allow_browser.rb")
      line "cx.modern_browser()?"
    end

    def halt_check
      case @performed
      when :yes then @done = true
      when :maybe
        line "if cx.performed { return }"
        still_open
      end
    end

    # From here on nothing has been sent, so variables hold what the paths that sent nothing gave them.
    def still_open
      @performed = :no
      @env.transform_values! { |v| v&.type == :if_open ? v.const : v }
    end

    # ---------- emitting ----------

    def line(s) = (flush; @code << s)

    def text(s)
      return if s.empty?
      no "output outside a template" unless @sink
      (@pending ||= +"") << s
    end

    def flush
      return unless @pending
      s, @pending = @pending, nil
      @code << "#{@sink}.push_str(#{Bor.str(s)})"
    end

    def fresh(name) = "#{name.to_s.gsub(/\W/, "")}_#{@slots += 1}"

    def slot(name, type)
      n = fresh(name)
      @hoist << "let #{n}: #{blood_type(type)} = #{zero(type)}"
      n
    end

    def blood_type(t)
      case t
      in Symbol then BLOOD_TYPE[t] || no("cannot store a #{t}")
      in [:opt, x] then "Option<#{blood_type(x)}>"
      in [:rec, k] then model(k).struct
      in [:list, k] then "Vec<#{model(k).struct}>"
      end
    end

    def zero(t)
      case t
      in Symbol then ZERO[t] || no("cannot store a #{t}")
      in [:opt, _] then ".None"
      in [:rec, k] then "#{model(k).struct}.blank()"
      in [:list, _] then "[]"
      end
    end

    def model(klass) = @models[klass] ||= Model.new(klass) { |k| model(k) }

    # An owned copy, for storing.
    def own(v)
      case v.type
      when :const then literal(v.const)
      when :int, :bool then v.code
      when Symbol, Array then v.code.match?(/\A[\w.#]+\z/) ? "#{v.code}.clone()" : v.code
      end
    end

    def literal(x)
      case x
      when Integer then x.abs < 2**62 ? x.to_s : no("integer too large")
      when true, false then x.to_s
      when nil then ".None"
      when String, Symbol then Bor.str(x)
      else no "cannot store #{x.class}"
      end
    end

    def const_type(x)
      case x
      when Integer then :int
      when true, false then :bool
      when String, Symbol then :str
      end
    end

    def const(x) = V.new(:const, nil, x)

    # ---------- variables ----------

    def assign(name, v, node)
      if v.const? || v.type.is_a?(Array) && %i[rel permitted model form errors error].include?(v.type[0]) || %i[html yield mixed].include?(v.type)
        @env[name] = v
        return v
      end
      # Ruby variables share a record; they never copy it.
      return @env[name] = v if record?(v)
      n = slot(name, v.type)
      line "#{n} = #{own(v)}"
      @env[name] = V.new(v.type, n)
    end

    def record?(v) = v.rec? || v.opt? && v.base.is_a?(Array)

    # Runs `blk` as one arm. An arm that cannot be compiled becomes a hand-over to Rails, which is
    # only possible while nothing has been written.
    def arm(before, perf, wrote, stored, known)
      saved, depth, stack, receiver, sink = @code, @depth, @stack.dup, @receiver, @sink
      @env, @performed, @wrote, @blocks, @known, @code = before.dup, perf, wrote, stored.dup, known, []
      begin
        yield
        flush
        [@code, @env, @performed, @wrote, @blocks]
      rescue Unsupported => e
        raise if wrote
        @pending = nil
        @depth, @stack, @receiver, @sink = depth, stack, receiver, sink
        @partial |= [e.message]
        @first_refusal = e
        [["fail bor.Punt { why: #{Bor.str(e.message[0, 90])} }"], before, :gone, wrote, stored]
      end
    ensure
      @code = saved
    end

    # `sure` is what a true condition proves is not nil.
    def branch(cond, yes, other, sure: nil)
      flush
      before, perf, wrote, stored, known = @env, @performed, @wrote, @blocks, @known
      arms = [[yes, sure ? known.merge(sure => true) : known], [other, known]].map { |blk, k| arm(before, perf, wrote, stored, k, &blk) }
      raise @first_refusal if arms.all? { |x| x[2] == :gone }
      @known = known
      @wrote = arms.any? { |x| x[3] }
      live = arms.reject { |x| x[2] == :gone }
      @env = live.size == 1 ? live[0][1] : (arms[0][1].keys | arms[1][1].keys).to_h { |k| [k, merge(k, arms)] }
      @blocks = live.size == 1 || arms[0][4] == arms[1][4] ? live[0][4] : stored.merge(changed(stored, arms)) 
      states = live.map { |x| x[2] }.uniq
      @performed = states.size == 1 ? states[0] : :maybe
      @code << "if #{cond} {" << arms[0][0].map { |l| "    #{l}" }
      @code << "} else {" << arms[1][0].map { |l| "    #{l}" } if arms[1][0].any?
      @code << "}"
      @code.flatten!
    end

    # content_for that differs between two paths cannot be used afterwards.
    def changed(stored, arms)
      keys = arms.flat_map { |x| x[4].reject { |k, v| stored[k].equal?(v) }.keys }.uniq
      keys.to_h { |k| [k, -> { no "content_for :#{k} depends on the path taken" }] }
    end

    def merge(name, arms)
      a, b = arms.map { |x| x[1][name] }
      return a if a == b
      sent = arms.map { |x| x[2] == :yes }
      if sent[0] ^ sent[1]
        v = sent[0] ? b : a
        return V.new(:if_open, name.to_s, v)
      end
      # A variable the other path never set is nil there. A remembered association is just forgotten.
      return V.new(:mixed, name.to_s) if name.start_with?("@%") && (a.nil? || b.nil?)
      both = [a || const(nil), b || const(nil)]
      records = both.reject { |v| v.const? && v.const.nil? }
      return merge_records(name, both, records, arms) if records.all? { |v| record?(v) } && records.map { |v| v.base == v.type ? v.type : v.base }.uniq.size == 1
      kinds = both.map { |v| v.const? ? const_type(v.const) || (:nil if v.const.nil?) : v.type }
      return V.new(:mixed, name.to_s) if kinds.any? { |k| k.nil? || k.is_a?(Symbol) && k != :nil && !BLOOD_TYPE[k] || k.is_a?(Array) && !%i[opt list].include?(k[0]) }
      plain = kinds.map { |k| k.is_a?(Array) && k[0] == :opt ? k[1] : k }.reject { |k| k == :nil }.uniq
      return V.new(:mixed, name.to_s) unless plain.size == 1
      optional = kinds.uniq.size > 1
      n = slot(name, optional ? [:opt, plain[0]] : plain[0])
      arms.each_with_index do |x, i|
        x[0] << "#{n} = #{optional && !both[i].opt? && kinds[i] != :nil ? ".Some(#{own(both[i])})" : own(both[i])}"
      end
      V.new(optional ? [:opt, plain[0]] : plain[0], n)
    end

    # A record that may be nil is a record slot plus a flag that says whether it is there.
    def merge_records(name, both, records, arms)
      klass = records[0].rec? ? records[0].type[1] : records[0].base[1]
      codes = records.map(&:code).uniq
      code = codes[0]
      if codes.size > 1
        return V.new(:mixed, name.to_s) if arms.any? { |x| x[1].count { |k, v| k != :"%value" && k != name && v && record?(v) && v.code == x[1][name]&.code } > 0 }
        code = slot(name, [:rec, klass])
        arms.each_with_index { |x, i| x[0] << "#{code} = #{both[i].code}.clone()" if both[i].code }
      end
      return V.new([:rec, klass], code) if both.all?(&:rec?)
      flag = slot("#{name}_there", :bool)
      arms.each_with_index { |x, i| x[0] << "#{flag} = #{both[i].rec? ? "true" : both[i].opt? ? both[i].extra : "false"}" }
      V.new([:opt, [:rec, klass]], code, nil, flag)
    end

    # ---------- statements ----------

    def statements(node)
      return const(nil) unless node
      last = const(nil)
      node.body.each do |n|
        last = statement(n)
      end
      last
    end

    def statement(n)
      if n.is_a?(Prism::ReturnNode)
        no "return with a value or before a response", n if n.arguments || @performed != :yes || @depth > 1
        line "return"
        return const(nil)
      end
      expr(n)
    end

    # Inlines a Ruby method from the app: arguments become locals, its value is its last expression.
    def inline(meth, args, receiver: nil)
      no "#{meth.name} is recursive" if @stack.include?(meth)
      if (to = @app.delegation(meth))
        target = on(receiver || no("delegate outside an object"), Call.new(to[:to], nil, nil, nil))
        return const(nil) if to[:allow_nil] && target.const? && target.const.nil?
        call = Call.new(meth.name, nil, nil, nil)
        no "delegated call with arguments" if args.any?
        return on(target, call) unless target.opt?
        return on(insist(target), call) unless to[:allow_nil]
        return choose(truth(target, nil), -> { on(sure(target), call) }, -> { const(nil) }, sure: target.code)
      end
      d = @app.method_node(meth)
      ps = d.parameters
      no "#{meth.name} takes keyword, block or rest arguments", d if ps && (ps.keywords.any? || ps.rest || ps.block || ps.posts.any? || ps.keyword_rest)
      req, opt = ps ? [ps.requireds, ps.optionals] : [[], []]
      no "wrong number of arguments for #{meth.name}", d unless args.size.between?(req.size, req.size + opt.size)
      outer = @env.reject { |k, _| k.to_s.start_with?("@") }
      ivars = @env.select { |k, _| k.to_s.start_with?("@") }
      @env = ivars
      (req + opt).each_with_index { |p, i| @env[p.name] = args[i] || expr(p.value) }
      @stack.push(meth)
      @depth += 1
      was, @receiver = @receiver, receiver
      result = d.body.is_a?(Prism::BeginNode) ? no("rescue in #{meth.name}", d) : statements(d.body)
      @receiver = was
      @depth -= 1
      @stack.pop
      @env = @env.select { |k, _| k.to_s.start_with?("@") }.merge(outer)
      result
    end

    # ---------- expressions ----------

    def expr(n)
      v = value(n)
      v.opt? && @known[v.code] ? sure(v) : v
    end

    # The value inside an optional that is known to be there.
    def sure(v) = record?(v) ? V.new(v.base, v.code) : V.new(v.base, "(#{v.code} ?? fail bor.Punt { why: \"nil\" })")

    # Ruby raises on nil here. Rails gets the request, and raises the same way.
    def insist(v)
      return sure(v) unless record?(v)
      line "if !#{v.extra} { fail bor.Punt { why: \"nil\" } }"
      V.new(v.base, v.code)
    end

    def value(n)
      case n
      when nil then const(nil)
      when Prism::StatementsNode then statements(n)
      when Prism::ParenthesesNode then expr(n.body)
      when Prism::StringNode, Prism::SymbolNode then const(n.is_a?(Prism::SymbolNode) ? n.unescaped.to_sym : n.unescaped.dup.force_encoding("UTF-8"))
      when Prism::IntegerNode then const(n.value)
      when Prism::TrueNode then const(true)
      when Prism::FalseNode then const(false)
      when Prism::NilNode then const(nil)
      when Prism::ArrayNode then array(n)
      when Prism::HashNode, Prism::KeywordHashNode then hash(n)
      when Prism::InterpolatedStringNode then interpolate(n)
      when Prism::InstanceVariableReadNode then read(@env[n.name] || const(nil), n)
      when Prism::LocalVariableReadNode then read(@env[n.name] || no("unknown local #{n.name}", n), n)
      when Prism::InstanceVariableWriteNode, Prism::LocalVariableWriteNode
        no "template-local variable named #{n.name}", n if n.name == :@output_buffer
        assign(n.name, expr(n.value), n)
      when Prism::InstanceVariableOrWriteNode, Prism::LocalVariableOrWriteNode
        assign(n.name, either(read(@env[n.name] || const(nil), n), n) { expr(n.value) }, n)
      when Prism::CallOrWriteNode
        r = expr(n.receiver)
        v = either(on(r, Call.new(n.read_name, nil, nil, n.location)), n) { expr(n.value) }
        attribute_write(r, n.read_name, v, n)
      when Prism::SelfNode then @receiver || no("self", n)
      when Prism::ConstantReadNode, Prism::ConstantPathNode then constant(n)
      when Prism::IfNode then conditional(n, n.predicate, n.statements, n.subsequent)
      when Prism::UnlessNode then conditional(n, n.predicate, n.else_clause, n.statements)
      when Prism::ElseNode then statements(n.statements)
      when Prism::AndNode, Prism::OrNode then logic(n)
      when Prism::CallNode then call(n)
      when Prism::YieldNode then yielded(n)
      else no "#{n.class.name.demodulize.delete_suffix("Node").underscore.humanize.downcase} is not supported yet", n
      end
    end

    def read(v, n)
      no "#{v.code} may hold different kinds of value here", n if %i[mixed if_open].include?(v.type)
      v
    end

    def constant(n)
      name = n.slice
      k = (@controller.const_get(name) rescue no("unknown constant #{name}", n))
      return V.new([:model, k]) if k.is_a?(Class) && k < ActiveRecord::Base
      return V.new([:current, k]) if k.is_a?(Class) && k < ActiveSupport::CurrentAttributes
      no "constant #{name}", n unless [String, Symbol, Integer, TrueClass, FalseClass, NilClass, Array, Hash].any? { |c| k.is_a?(c) } && Ractor.shareable?(k.dup.freeze)
      const(k)
    end

    def array(n)
      vs = n.elements.map { |e| expr(e) }
      vs.all?(&:const?) ? const(vs.map(&:const)) : no("array with values known only at run time", n)
    end

    def hash(n)
      pairs = n.elements.map do |e|
        no "hash splat", e unless e.is_a?(Prism::AssocNode)
        k = expr(e.key)
        no "computed hash key", e unless k.const?
        [k.const, e.value.is_a?(Prism::ImplicitNode) ? expr(e.value.value) : expr(e.value)]
      end
      pairs.all? { |_, v| v.const? } ? const(pairs.to_h { |k, v| [k, v.const] }) : V.new([:hash], nil, nil, pairs.to_h)
    end

    def interpolate(n)
      parts = n.parts.map do |p|
        next const(p.unescaped) if p.is_a?(Prism::StringNode)
        no "interpolation", p unless p.is_a?(Prism::EmbeddedStatementsNode)
        to_s(expr(p.statements), p)
      end
      return const(parts.map { |v| v.const.to_s }.join) if parts.all?(&:const?)
      t = fresh(:text)
      line "let #{t}: str = \"\""
      parts.each { |v| line v.opt? ? "if #{v.code} is .Some(x) { #{t}.push(x) }" : "#{t}.push(#{v.const? ? Bor.str(v.const) : v.code})" }
      V.new(:str, t)
    end

    # A :str (or optional :str) for any printable value.
    def to_s(v, node = nil)
      return const(v.const.to_s) if v.const?
      case v.type
      in :str then v
      in :int | :bool then V.new(:str, "\"${#{v.code}}\"")
      in :dec then V.new(:str, "#{v.code}.s")
      in :time then V.new(:str, "bor.time_text(#{v.code})")
      in [:opt, :str] then v
      in [:opt, Symbol => k] then V.new([:opt, :str], "bor.#{k}_s(#{v.code})")
      else no "cannot turn this into text", node
      end
    end

    # A Blood condition with Ruby's rules, or true/false when known now.
    def truth(v, node)
      return !!v.const if v.const?
      case v.type
      in :bool then v.code
      in :int | :str | :dec | :time | :html then true
      in [:opt, :bool] then "(#{v.code} ?? false)"
      in [:opt, [:rec, _]] then v.extra
      in [:opt, _] then "#{v.code}.is_some()"
      in [:rec | :list | :rel | :errors, *] then true
      else no "cannot test this value", node
      end
    end

    def conditional(n, pred, yes, other)
      p = expr(pred)
      c = truth(p, pred)
      return yes ? expr(yes) : const(nil) if c == true
      return other ? expr(other) : const(nil) if c == false
      choose(c, -> { yes ? expr(yes) : const(nil) }, -> { other ? expr(other) : const(nil) }, sure: (p.code if p.opt?))
    end

    # A branch that has a value.
    def choose(cond, yes, other, sure: nil)
      keep = ->(blk) { -> { @env[:"%value"] = blk.call } }
      branch(cond, keep.(yes), keep.(other), sure: sure)
      v = @env.delete(:"%value") || const(nil)
      return v.const if v.type == :if_open
      v.type == :mixed ? V.new(:mixed, "this value") : v
    end

    # l || r, with r only worked out when it is needed.
    def either(l, n)
      t = truth(l, n)
      return l if t == true
      return yield if t == false
      choose(t, -> { l.opt? ? sure(l) : l }, -> { yield }, sure: (l.code if l.opt?))
    end

    def logic(n)
      l = expr(n.left)
      t = truth(l, n.left)
      and_ = n.is_a?(Prism::AndNode)
      return and_ ? expr(n.right) : l if t == true
      return and_ ? l : expr(n.right) if t == false
      quick = simple(n, l, t, and_) and return quick
      return either(l, n) { expr(n.right) } unless and_
      choose(t, -> { statement(n.right) }, -> { l.type == :bool ? const(false) : const(nil) }, sure: (l.code if l.opt?))
    end

    # Both sides as one Blood expression, when the right side needs no statements of its own.
    def simple(n, l, t, and_)
      return if n.right.is_a?(Prism::ReturnNode)
      flush
      size, hoisted, env, known, blocks, partial = @code.size, @hoist.size, @env.dup, @known, @blocks.dup, @partial.dup
      stack, depth, receiver = @stack.dup, @depth, @receiver
      @known = known.merge(l.code => true) if and_ && l.opt?
      r = begin
        expr(n.right)
      rescue Unsupported
        @stack, @depth, @receiver = stack, depth, receiver
        nil
      end
      @known = known
      clean = r && @code.size == size && @pending.nil? && @env == env
      if clean
        flags = [l, r].all? { |v| v.type == :bool || v.const? && [true, false].include?(v.const) }
        return V.new(:bool, "(#{t} #{and_ ? "&&" : "||"} #{truth(r, n.right)})") if flags
        return V.new(:str, "(#{l.code} ?? #{own(r)})") if !and_ && l.type == [:opt, :str] && (r.type == :str || r.const.is_a?(String))
      end
      @code.slice!(size..)
      @hoist.slice!(hoisted..)
      @pending, @env, @blocks, @partial = nil, env, blocks, partial
      nil
    end

    # ---------- calls ----------

    def call(n)
      name = n.name
      return output(n) if n.receiver.is_a?(Prism::InstanceVariableReadNode) && n.receiver.name == :@output_buffer
      return const(expr(n.receiver).const) if name == :freeze && n.receiver.is_a?(Prism::StringNode)
      return safely(n) if n.safe_navigation?
      no "block argument", n if n.block.is_a?(Prism::BlockArgumentNode)
      return self_call(n) if n.receiver.nil? || n.receiver.is_a?(Prism::SelfNode)
      on(expr(n.receiver), n)
    end

    # receiver&.name
    def safely(n)
      r = expr(n.receiver)
      return const(nil) if r.const? && r.const.nil?
      return on(r, n) unless r.opt?
      choose(truth(r, n), -> { on(sure(r), n) }, -> { const(nil) }, sure: r.code)
    end

    def args(n) = (n.arguments&.arguments || []).map { |a| expr(a) }

    def on(r, n)
      name = n.name
      a = nil
      if r.const?
        a = args(n)
        no "block on a constant", n if n.block
        return const(r.const.public_send(name, *a.map(&:const))) if a.all?(&:const?) && [String, Symbol, Integer, Array, Hash, NilClass, TrueClass, FalseClass].include?(r.const.class) && r.const.class.instance_method(name).owner.name !~ /Kernel|Object/ | %i[nil? ! == !=].include?(name)
        no "#{r.const.class}##{name}", n
      end
      return V.new(:bool, negate(r, n)) if name == :!
      case r.type
      in [:model, k] then model_call(k, n)
      in [:rec, k] then record_call(r, k, n)
      in [:rel, k] then relation_call(r, k, n)
      in [:errors, *] then errors_call(r, n)
      in [:error] then V.new(:str, "#{r.code}.1").then { |v| name == :full_message ? v : no("error.#{name}", n) }
      in [:form, *] then form_call(r, n)
      in [:params] then params_call(n)
      in [:opt, _] if %i[nil? present? blank? to_s].include?(name) then optional_call(r, n)
      in [:opt, _] then on(insist(r), n)
      in [:current, k] then current_call(r, k, n)
      in [:cookies] then name == :signed ? V.new([:signed]) : no("cookies.#{name}", n)
      in [:signed] then name == :[] ? V.new([:opt, :int], "cx.signed_int(#{Bor.str(key(args(n)[0], n))})?") : no("cookies.signed.#{name}", n)
      in [:format] then format_call(r, n)
      in [:flash] then name == :[] ? V.new([:opt, :str], "cx.flash_get(#{Bor.str(key(args(n)[0], n))})") : no("flash.#{name}", n)
      in [:tag] then helper(n) { |m, *a, **o| @view.tag.public_send(m, *a, **o) }
      else scalar_call(r, n)
      end
    end

    def negate(r, n)
      t = truth(r, n)
      t == true ? "false" : t == false ? "true" : "!#{t}"
    end

    def optional_call(r, n)
      case n.name
      when :nil? then V.new(:bool, record?(r) ? "!#{r.extra}" : "#{r.code}.is_none()")
      when :present?, :blank? then return V.new(:bool, name_flag(r, n.name)) if record?(r)
        text_present(r, n)
      when :to_s then V.new(:str, "(#{to_s(r).code} ?? \"\")")
      end
    end

    def name_flag(r, name) = name == :present? ? r.extra : "!#{r.extra}"

    def text_present(r, n)
      no "#{n.name} on #{r.base}", n unless r.base == :str
      V.new(:bool, "#{"!" if n.name == :present?}(bor.is_blank(#{r.code})?)")
    end

    # ActiveSupport::CurrentAttributes: values that live as long as the request.
    def current_call(r, k, n)
      return @env[:"@#{k}.#{n.name}"] || const(nil) if attribute?(k, n.name)
      return attribute_write(r, n.name.to_s.chomp("=").to_sym, args(n)[0], n) if n.name.end_with?("=") && attribute?(k, n.name.to_s.chomp("=").to_sym)
      no "#{k}.#{n.name}", n unless k.method_defined?(n.name) && @app.in_app?(k.instance_method(n.name))
      inline(k.instance_method(n.name), args(n), receiver: r)
    end

    def attribute?(k, name) = k.method_defined?(name) && k.method_defined?("#{name}=") && k.instance_method(name).source_location[0].end_with?("current_attributes.rb") && k.instance_method("#{name}=").source_location[0].end_with?("current_attributes.rb")

    def attribute_write(r, name, v, n)
      no "assigning #{name}", n unless r.type[0] == :current && attribute?(r.type[1], name)
      assign(:"@#{r.type[1]}.#{name}", v, n)
    end

    def scalar_call(r, n)
      a = args(n)
      no "a block here", n if n.block
      num = ->(v) { v.type == :int || v.const.is_a?(Integer) }
      code = ->(v) { v.const? ? literal(v.const) : v.code }
      case [r.type, n.name]
      in [:int, :+ | :- | :*] if num.(a[0]) then V.new(:int, "bor.#{{ :+ => "add", :- => "sub", :* => "mul" }[n.name]}(#{r.code}, #{code.(a[0])})?")
      in [:int, :== | :!= | :< | :> | :<= | :>=] if num.(a[0]) then V.new(:bool, "(#{r.code} #{n.name} #{code.(a[0])})")
      in [:int, :zero?] then V.new(:bool, "(#{r.code} == 0)")
      in [:str, :== | :!=] if a[0].type == :str || a[0].const.is_a?(String) then V.new(:bool, "(#{r.code} #{n.name} #{code.(a[0])})")
      in [:str, :empty?] then V.new(:bool, "#{r.code}.is_empty()")
      in [:str | :int | :bool | :dec, :to_s] then to_s(r, n)
      in [Symbol, :nil?] then const(false)
      else no "#{r.type}##{n.name} is not supported yet", n
      end
    end

    # ---------- models and queries ----------

    # Runs `op` once on the live app with markers in place of run-time values and returns the SQL
    # ActiveRecord really sends, with the Blood expression for each bound value.
    def capture(klass, holes, node, required: [])
      queries = Bor.sql { yield }
      no "this needs #{queries.size} queries", node unless queries.size == 1
      text, binds = queries.first
      no "this query writes", node unless text.match?(/\ASELECT/i)
      used = []
      vals = binds.map do |b|
        if holes.key?(b) then used << b; holes[b]
        elsif b.nil? then "sql.Val.Null"
        elsif b.is_a?(Integer) then "sql.Val.Int(#{b})"
        elsif b.is_a?(String) then "sql.Val.Text(#{Bor.str(b)})"
        else no "bound #{b.class}", node
        end
      end
      no "a run-time value did not reach the query unchanged", node if ((required | (@required || [])) & holes.keys - used).any?
      no "a run-time value is written into the SQL text", node if holes.keys.any? { |h| text.downcase.include?(h.to_s.strip.downcase) }
      [text, vals]
    end

    # A marker for a run-time argument plus how to bind the real value. Text markers have capitals
    # and outer spaces, so a normalised attribute or a lower-casing scope shows itself.
    def marker(v, node)
      @marks = (@marks || 0) + 1
      case v.type
      when :int then [918_100_000 + @marks, "sql.Val.Int(#{v.code})"]
      when :str then [" BorArg#{@marks}Z ", "sql.Val.Text(#{own(v)})"]
      else no "query value that may be nil or is not text or a number", node
      end
    end

    def live(v, holes, node)
      return v.const if v.const?
      return v.extra.transform_values { |x| live(x, holes, node) } if v.type == [:hash]
      m, bind = marker(v, node)
      holes[m] = bind
      (@required ||= []) << m
      m
    end

    RELATION = %i[all where order limit offset includes preload joins left_joins distinct reorder rewhere not none].freeze

    def model_call(klass, n)
      m = model(klass)
      a = args(n)
      case n.name
      when :new, :build
        v = V.new([:rec, klass], slot(klass.model_name.element, [:rec, klass]))
        line "#{v.code} = #{m.struct}.blank()"
        attributes(v, klass, a[0], n) if a[0]
        v
      when :find then find(klass, klass.all, a[0], n)
      else
        if RELATION.include?(n.name) || klass.respond_to?(n.name) && klass.singleton_class.instance_method(n.name).then { |x| klass.send(:generated_relation_methods).method_defined?(n.name) && !ActiveRecord::Querying.method_defined?(n.name) }
          relation(klass, V.new([:rel, klass], nil, klass.all, {}), n.name, a, n)
        else relation_call(V.new([:rel, klass], nil, klass.all, {}), klass, n, a)
        end
      end
    end

    def relation(klass, r, name, a, n)
      holes = r.extra.dup
      vals = a.map { |v| live(v, holes, n) }
      kw = vals.last.is_a?(Hash) && n.arguments&.arguments&.last.is_a?(Prism::KeywordHashNode) ? vals.pop : {}
      rel = r.const.public_send(name, *vals, **kw)
      no "#{name} did not return a relation", n unless rel.is_a?(ActiveRecord::Relation)
      V.new([:rel, klass], nil, rel, holes)
    end

    def query(klass, holes, node, required: [], &op)
      sql, vals = capture(klass, holes, node, required: required, &op)
      no "query selects something other than #{klass.table_name} columns", node unless sql.match?(/\ASELECT (DISTINCT )?"#{klass.table_name}"\.\* FROM/)
      t = fresh(:binds)
      line "let #{t}: Vec<sql.Val> = [#{vals.join(", ")}]"
      [sql, t]
    end

    def load_all(r, klass, n)
      # Preloading only saves queries. Here associations are read when they are used.
      no "eager_load or references", n if r.const.eager_loading?
      sql, t = query(klass, r.extra, n) { r.const.except(:includes, :preload).load }
      rows = slot(klass.model_name.plural, [:list, klass])
      m = model(klass)
      line "#{rows} = []"
      line "for row in move sql.query_as<#{m.row}>(#{Bor.str(sql)}, #{t})? { #{rows}.push(#{m.struct}.of(move row)) }"
      V.new([:list, klass], rows)
    end

    def find(klass, rel, id, n)
      m = model(klass)
      key = 918_199_999
      sql, t = query(klass, { key => "sql.Val.Int(#{id_code(id, n)})" }, n) { rel.find_by(id: key) }
      v = slot(klass.model_name.element, [:rec, klass])
      line "#{v} = #{m.struct}.of(sql.query_opt<#{m.row}>(#{Bor.str(sql)}, #{t})? ?? fail bor.Punt { why: \"record not found\" })"
      V.new([:rec, klass], v)
    end

    def id_code(v, n)
      return v.const.to_s if v.const.is_a?(Integer)
      case v.type
      in :int then v.code
      in :str then "bor.cast_id(#{v.code})?"
      in [:opt, :str] then "bor.cast_id(#{v.code} ?? \"\")?"
      else no "this id", n
      end
    end

    def relation_call(r, klass, n, given = nil)
      a = given || (n.block ? [] : args(n))
      case n.name
      when :find then find(klass, r.const, a[0], n)
      when :find_by, :first, :last, :take
        no "#{n.name} with these arguments", n if n.name == :find_by ? a.size != 1 : a.any?
        holes = r.extra.dup
        vals = a.map { |v| live(v, holes, n) }
        rel = r.const.except(:includes, :preload)
        load_one(klass, holes, klass.model_name.element, n) { vals[0].is_a?(Hash) ? rel.public_send(n.name, **vals[0]) : rel.public_send(n.name, *vals) }
      when :count, :size
        no "count with arguments", n if a.any? || n.block
        sql, vals = capture(klass, r.extra, n) { r.const.count }
        t = fresh(:binds)
        line "let #{t}: Vec<sql.Val> = [#{vals.join(", ")}]"
        c = slot(:count, :int)
        line "#{c} = sql.scalar<i64>(#{Bor.str(sql)}, #{t})?"
        V.new(:int, c)
      when :each then each(load_all(r, klass, n), n)
      when :any?, :none?, :empty?, :exists?
        no "#{n.name} with arguments", n if a.any? || n.block
        c = relation_call(r, klass, Call.new(:count), [])
        V.new(:bool, "(#{c.code} #{%i[any? exists?].include?(n.name) ? ">" : "=="} 0)")
      else
        no "#{n.name} on a query", n unless (RELATION.include?(n.name) || klass.send(:generated_relation_methods).method_defined?(n.name)) && n.block.nil?
        relation(klass, r, n.name, a, n)
      end
    end

    def each(list, n)
      b = n.block
      no "each without a block", n unless b.is_a?(Prism::BlockNode) && b.parameters&.parameters&.requireds&.size == 1
      item = b.parameters.parameters.requireds[0].name
      loop_over(list, item) { statements(b.body) }
      list
    end

    def loop_over(list, item)
      x = fresh(item)
      keep = @env[item]
      snapshot = @env.dup
      line "for #{x} in #{list.code} {"
      @env[item] = V.new(list.type[0] == :list ? [:rec, list.type[1]] : [:error], x)
      yield
      flush
      changed = @env.reject { |k, v| k == item || !snapshot.key?(k) || snapshot[k] == v }
      no "variable #{changed.keys.first} changes inside a loop" if changed.any?
      no "a response inside a loop" if @performed != :no
      line "}"
      @env = snapshot
      keep ? @env[item] = keep : @env.delete(item)
    end

    def attributes(v, klass, given, node)
      m = model(klass)
      touched(v)
      case given.type
      in [:permitted, scope, names]
        names.each do |attr|
          k = m.kind(attr) or no "assigning #{attr}, which is not a column", node
          no "#{attr} has its own writer", node unless m.plain?("#{attr}=")
          no "assigning a time from a form", node if k == :time
          line "if cx.param(#{Bor.str("#{scope}[#{attr}]")}) is .Some(x) { #{v.code}.set_#{Bor.id(attr.to_s)}(x)? }"
        end
      else no "attributes that do not come from permitted params", node
      end
    end

    # A changed record may point at different associated records, and its columns may now be nil.
    def touched(r)
      @env.reject! { |k, _| k.to_s.start_with?("@%#{r.code}.") }
      @known = @known.reject { |code, _| code.start_with?("#{r.code}.") }
    end

    def record_call(r, klass, n)
      m = model(klass)
      name = n.name
      if (k = m.kind(name)) && m.plain?(name)
        no "arguments to #{name}", n if n.arguments
        return V.new(:int, "#{r.code}.id()") if name == :id
        return V.new([:opt, k], "#{r.code}.row.#{Bor.id(name.to_s)}")
      end
      a = args(n)
      case name
      when :save, :update
        why = m.write_error and no "saving #{klass}: #{why}", n
        attributes(r, klass, a[0], n) if name == :update
        ok = slot(:ok, :bool)
        line "#{ok} = #{r.code}.save(mut cx)?"
        touched(r)
        @wrote = true
        V.new(:bool, ok)
      when :destroy, :destroy!
        why = m.destroy_blockers.first and no "destroying #{klass}: #{why}", n
        line "#{r.code}.destroy(mut cx)?"
        @wrote = true
        r
      when :errors then V.new([:errors, klass], r.code)
      when :persisted? then V.new(:bool, "#{r.code}.saved")
      when :new_record? then V.new(:bool, "!#{r.code}.saved")
      when :to_param then V.new(:str, "\"${#{r.code}.id()}\"")
      else
        if (assoc = klass.reflect_on_association(name)) then association(r, klass, assoc, n)
        elsif klass.method_defined?(name) && @app.in_app?(klass.instance_method(name)) then inline(klass.instance_method(name), a, receiver: r)
        else no "#{klass}##{name}", n
        end
      end
    end

    def association(r, klass, assoc, n)
      no "#{assoc.name} through or polymorphic association", n if assoc.options[:polymorphic]
      m = model(klass)
      rec, marks = m.marker
      holes = marks.to_h { |v, c| [v, "bor.#{m.columns.assoc(c)[2]}_val(#{r.code}.row.#{Bor.id(c)})"] }
      target = assoc.klass
      return V.new([:rel, target], nil, rec.public_send(assoc.name).scope, holes) if assoc.collection?
      memo = :"@%#{r.code}.#{assoc.name}"
      return @env[memo] if @env[memo] && !%i[mixed if_open].include?(@env[memo].type)
      @env[memo] = load_one(target, holes, assoc.name, n) { rec.public_send(assoc.name) }
    end

    # One record or nil.
    def load_one(klass, holes, name, n, required: [], &op)
      sql, t = query(klass, holes, n, required: required, &op)
      m = model(klass)
      v, flag = slot(name, [:rec, klass]), slot("#{name}_there", :bool)
      line "#{flag} = false"
      line "if sql.query_opt<#{m.row}>(#{Bor.str(sql)}, #{t})? is .Some(row) { #{v} = #{m.struct}.of(row.clone())"
      line "    #{flag} = true }"
      V.new([:opt, [:rec, klass]], v, nil, flag)
    end

    def errors_call(r, n)
      case n.name
      when :any? then V.new(:bool, "!#{r.code}.errs.is_empty()")
      when :empty?, :none? then V.new(:bool, "#{r.code}.errs.is_empty()")
      when :count, :size then V.new(:int, "#{r.code}.errs.len().to_i64()")
      when :each then each(V.new([:errs], "#{r.code}.errs"), n)
      else no "errors.#{n.name}", n
      end
    end

    # ---------- calls on self ----------

    def self_call(n)
      name = n.name
      return read(@env[name], n) if n.variable_call? && @env.key?(name)
      return on(@receiver, n) if @receiver
      case name
      when :params then return V.new([:params])
      when :cookies then return V.new([:cookies])
      when :flash then return V.new([:flash])
      when :tag then return n.arguments ? helper(n) : V.new([:tag])
      when :respond_to then return respond_to(n)
      when :content_for? then return const(@blocks.key?(args(n)[0].const&.to_sym))
      when :notice, :alert then return V.new([:opt, :str], "cx.flash_get(#{Bor.str(name)})")
      when :render then return @sink ? render_partial(n) : render_action(n)
      when :redirect_to then return redirect(n)
      when :head then return head(n)
      when :content_for then return content_for(n)
      when :csrf_meta_tags then return csrf_meta
      when :turbo_frame_request? then return const(false)
      when :csp_meta_tag then return const("".html_safe)
      when :form_with then return form_with(n)
      when :pluralize then return pluralize(n)
      when :raise then no "raise", n
      end
      owner = @sink ? @view : @controller.allocate
      meth = owner.respond_to?(name, true) ? (owner.method(name).unbind rescue nil) : nil
      no "unknown method #{name}", n unless meth
      return inline(meth, args(n)) if @app.in_app?(meth)
      return route_helper(n) if name.match?(/_(path|url)\z/) && @view.respond_to?(name)
      no "#{name} is not supported yet", n unless @sink && (PURE_HELPERS + GEM_HELPERS).include?(meth.owner.name) && !IMPURE.include?(name)
      helper(n)
    end

    def params_call(n)
      a = args(n)
      case n.name
      when :[] then V.new([:opt, :str], "cx.scalar(#{Bor.str(key(a[0], n))})?")
      when :expect
        if a.size == 1 && a[0].const.is_a?(Symbol) then V.new(:str, "(cx.scalar(#{Bor.str(a[0].const)})? ?? fail bor.Punt { why: \"missing param\" })")
        elsif a.size == 1 && a[0].const.is_a?(Hash) && a[0].const.size == 1 then permitted(*a[0].const.first, n)
        else no "this params.expect", n
        end
      when :require
        no "params.require", n unless a[0]&.const.is_a?(Symbol)
        V.new([:scope, a[0].const])
      else no "params.#{n.name}", n
      end
    end

    def key(v, n) = v.const.is_a?(Symbol) || v.const.is_a?(String) ? v.const.to_s : no("computed param name", n)

    def permitted(scope, names, n)
      no "nested or array params", n unless names.is_a?(Array) && names.all?(Symbol)
      line "cx.need_scope(#{Bor.str(scope)}, [#{names.map { |x| Bor.str(x) }.join(", ")}])?"
      V.new([:permitted, scope, names])
    end

    # ---------- responses ----------

    # Only HTML is native, so each format.html block can run where it is met. That is the same as
    # Rails' own order as long as the block does nothing after choosing its formats.
    def respond_to(n)
      no "a second response", n if @performed != :no
      b = n.block
      no "respond_to without a block", n unless b.is_a?(Prism::BlockNode) && b.parameters&.parameters&.requireds&.size == 1
      f = b.parameters.parameters.requireds[0].name
      names = formats(b.body, f)
      no "respond_to without format.html", n unless names.include?(:html)
      tail_only(b.body, f)
      line "cx.plain_html()?" if names.first != :html || names.include?(:turbo_stream) || names.include?(:any)
      keep = @env[f]
      @env[f] = V.new([:format])
      statements(b.body)
      no "a path without format.html", n unless %i[yes gone].include?(@performed)
      keep ? @env[f] = keep : @env.delete(f)
      const(nil)
    end

    def formats(node, f)
      found, stack = [], [node]
      while (x = stack.shift)
        found << x.name if format_node?(x, f)
        stack.unshift(*x.compact_child_nodes)
      end
      found
    end

    def format_node?(x, f) = x.is_a?(Prism::CallNode) && x.receiver.is_a?(Prism::LocalVariableReadNode) && x.receiver.name == f

    def tail_only(body, f)
      chosen = false
      body&.body&.each do |x|
        if format_node?(x, f) then chosen = true
        elsif x.is_a?(Prism::IfNode) || x.is_a?(Prism::UnlessNode)
          no "code after a format was chosen", x if chosen
          [x.statements, x.is_a?(Prism::IfNode) ? x.subsequent : x.else_clause].compact.each do |y|
            y = y.statements if y.is_a?(Prism::ElseNode)
            y.is_a?(Prism::StatementsNode) ? tail_only(y, f) : tail_only(Struct.new(:body).new([y]), f)
          end
          chosen = true
        else no "code after a format was chosen", x if chosen
        end
      end
    end

    def format_call(_, n)
      return const(nil) unless n.name == :html
      no "format.html with arguments", n if n.arguments
      if n.block
        no "format.html with variants", n if n.block.parameters
        statements(n.block.body)
      end
      implicit_render
      const(nil)
    end

    def status(v, default, n)
      return default unless v
      no "computed status", n unless v.const?
      Rack::Utils.status_code(v.const)
    end

    def options(n)
      a = args(n)
      h = a.last && (a.last.const.is_a?(Hash) || a.last.type == [:hash]) ? a.pop : nil
      h = h.nil? ? {} : h.const? ? h.const.transform_values { |x| const(x) } : h.extra
      [a, h]
    end

    def redirect(n)
      a, o = options(n)
      no "a second response", n if @performed != :no
      code = status(o.delete(:status), 302, n)
      %i[notice alert].each do |k|
        v = o.delete(k) or next
        s = to_s(v, n)
        no "optional flash", n if s.opt?
        line "cx.flash_set(#{Bor.str(k)}, #{s.const? ? Bor.str(s.const) : s.code})"
      end
      no "redirect option #{o.keys.first}", n if o.any?
      to = a[0]
      path = to.rec? ? record_path(to, n) : to_s(to, n)
      no "redirect target", n if path.opt? || path.const? && !path.const.start_with?("/")
      line "cx.redirect(#{path.const? ? Bor.str(path.const) : path.code}, #{code})"
      @performed = :yes
      const(nil)
    end

    def head(n)
      a, o = options(n)
      no "head options", n if o.any? || @performed != :no
      line "cx.status = #{status(a[0], 200, n)}"
      line "cx.performed = true"
      @performed = :yes
      const(nil)
    end

    def implicit_render
      return if %i[yes gone].include?(@performed)
      if @performed == :maybe
        branch("!cx.performed", -> { still_open; template(@current, 200) }, -> { @performed = :yes })
      else template(@current, 200)
      end
      @performed = :yes
    end

    def render_action(n)
      a, o = options(n)
      no "a second response", n if @performed != :no
      code = status(o.delete(:status), 200, n)
      name = a[0]&.const || o.delete(:action)&.const
      no "this kind of render", n if o.any? || name.nil?
      template(name.to_s, code)
      @performed = :yes
      const(nil)
    end

    def lookup(name, partial, node = nil)
      prefixes = name.include?("/") ? [] : @controller._prefixes
      ctx = ActionView::LookupContext.new(@controller._view_paths, { formats: [:html], locale: [I18n.locale] }, @controller._prefixes)
      no "template #{name} is missing", node unless ctx.exists?(name, prefixes, partial)
      t = ctx.find(name, prefixes, partial)
      no "#{t.short_identifier} is not ERB", node unless t.handler.is_a?(ActionView::Template::Handlers::ERB)
      unless partial || name.start_with?("layouts/")
        every = ActionView::LookupContext.new(@controller._view_paths, { formats: Mime::SET.symbols, locale: [I18n.locale] }, @controller._prefixes)
        # Rails tries HTML first for a request that accepts anything. Only Turbo's own type comes before it.
        line "cx.plain_html()?" if every.find_all(name, prefixes, partial).any? { |x| x.format == :turbo_stream }
      end
      t
    end

    def template(name, code)
      @blocks = {}
      line "cx.status = #{code}"
      line "cx.ctype = \"text/html; charset=utf-8\""
      body = fresh(:body)
      line "let #{body} = std.bytes.Bytes.with_capacity(8192)"
      erb(lookup(name, false), body, {})
      layout = @controller.new.tap { |c| c.request = @view.controller.request; c.response = ActionDispatch::Response.new; c.action_name = @route.action }.send(:_layout, @controller.new.lookup_context.tap { |l| l.formats = [:html] }, [:html], []) 
      if layout
        l = layout.is_a?(ActionView::Template) ? layout : lookup(layout.to_s.include?("/") ? layout.to_s : "layouts/#{layout}", false)
        @body = body
        erb(l, "cx.out", {})
      else line "cx.out = move #{body}"
      end
      line "cx.performed = true"
    end

    # Compiles a template into `sink`. Its ERB is translated to Ruby by Rails' own handler.
    def erb(t, sink, locals)
      flush
      no "#{t.short_identifier} renders itself" if @stack.include?(t.identifier)
      src = ActionView::Template::Handlers::ERB::Erubi.new(t.source, escape: false, trim: ActionView::Template::Handlers::ERB.erb_trim_mode == "-").src
      parsed = Prism.parse("def template; #{src}\nend")
      no "#{t.short_identifier} does not parse" if parsed.failure?
      outer = @env.reject { |k, _| k.to_s.start_with?("@") }
      @env = @env.select { |k, _| k.to_s.start_with?("@") }.merge(locals)
      was, @sink = @sink, sink
      @stack.push(t.identifier)
      top = parsed.value.statements.body[0].body
      top.body.pop if top.body.last.is_a?(Prism::InstanceVariableReadNode)
      begin
        statements(top)
      rescue Unsupported => e
        raise e if e.message.include?(".erb")
        raise Unsupported, "#{t.short_identifier}#{":#{e.node.location.start_line}" if e.node}: #{e.message}"
      end
      flush
      @stack.pop
      @sink = was
      @env = @env.select { |k, _| k.to_s.start_with?("@") }.merge(outer)
    end

    def output(n)
      x = n.arguments.arguments[0]
      %i[safe_append= safe_expr_append=].include?(n.name) ? text(expr(x).const) : emit(x, n)
      const(nil)
    end

    # Prints the value of an expression. The branches of an `if` each print their own.
    def emit(x, n)
      case x
      when nil then nil
      when Prism::ParenthesesNode, Prism::ElseNode then emit(x.is_a?(Prism::ElseNode) ? x.statements : x.body, n)
      when Prism::StatementsNode
        x.body[0..-2].each { |y| statement(y) }
        emit(x.body.last, n)
      when Prism::IfNode, Prism::UnlessNode
        yes, other = x.is_a?(Prism::IfNode) ? [x.statements, x.subsequent] : [x.else_clause, x.statements]
        p = expr(x.predicate)
        c = truth(p, x.predicate)
        return emit(c ? yes : other, n) if c == true || c == false
        branch(c, -> { emit(yes, n) }, -> { emit(other, n) }, sure: (p.code if p.opt?))
      else show(expr(x), n)
      end
    end

    def show(v, n)
      if v.const?
        text(ERB::Util.html_escape(v.const.is_a?(Array) || v.const.is_a?(Hash) ? no("printing #{v.const.class}", n) : v.const.to_s).to_str)
      elsif v.type == :html then v.extra.call
      elsif v.type == :int then line "#{@sink}.push_i64(#{v.code})"
      else
        s = to_s(v, n)
        line "bor.#{s.opt? ? "esc_opt" : "esc"}(mut #{@sink}, #{s.code})"
      end
    end

    def yielded(n)
      no "yield outside a layout", n unless @sink == "cx.out" && @body
      a = args(n)
      return V.new(:html, nil, nil, -> { line "cx.out.push_bytes(#{@body})" }) if a.empty?
      stored(a[0].const)
    end

    def stored(name) = (@blocks[name.to_sym] ? V.new(:html, nil, nil, @blocks[name.to_sym]) : const("".html_safe))

    def content_for(n)
      no "content_for with a block", n if n.block
      a = args(n)
      no "content_for name", n unless a[0].const?
      name = a[0].const.to_sym
      return @blocks[name] ? V.new(:html, nil, nil, @blocks[name]) : const(nil) if a.size == 1
      v = a[1]
      if v.const? then was = @blocks[name]; @blocks[name] = -> { was&.call; show(v, n) }
      else
        s = to_s(v, n)
        keep = slot(name, s.type)
        line "#{keep} = #{own(s)}"
        was = @blocks[name]
        @blocks[name] = -> { was&.call; show(V.new(s.type, keep), n) }
      end
      const(nil)
    end

    def render_partial(n)
      a, o = options(n)
      if a.size == 1 && (a[0].rec? || a[0].type.is_a?(Array) && %i[list rel].include?(a[0].type[0]))
        no "render options", n if o.any?
        klass = a[0].type[1]
        path = klass.new.to_partial_path
        item = File.basename(path).to_sym
        return V.new(:html, nil, nil, -> { erb(lookup(path, true, n), @sink, { item => a[0] }) }) if a[0].rec?
        list = a[0].type[0] == :rel ? load_all(a[0], klass, n) : a[0]
        no "partial counter", n if lookup(path, true, n).source.match?(/#{item}_(counter|iteration)/)
        return V.new(:html, nil, nil, -> { loop_over(list, item) { erb(lookup(path, true, n), @sink, { item => @env[item] }) } })
      end
      name = a[0]&.const || o.delete(:partial)&.const
      o = o[:locals].extra || o[:locals].const.transform_values { |x| const(x) } if o.keys == [:locals]
      no "this kind of render", n unless name.is_a?(String) && a.size <= 1 && (o.keys & %i[collection as layout object spacer_template cached inline plain html]).empty?
      V.new(:html, nil, nil, -> { erb(lookup(name, true, n), @sink, o.transform_keys(&:to_sym)) })
    end

    # ---------- helpers, by probing the real ones ----------

    def pieces(parts, codes)
      parts.each do |p|
        next text(p) if p.is_a?(String)
        codes.fetch(p.arg).then { |c| c.respond_to?(:call) ? c.call(p.enc) : hole(c, p.enc) }
      end
    end

    def hole(code, enc)
      line case enc
           when :html then "bor.esc(mut #{@sink}, #{code})"
           when :raw then "#{@sink}.push_str(#{code})"
           when :url, :url_html then "bor.url(mut #{@sink}, #{code})"
           end
    end

    def int_text(code) = ->(_) { line "#{@sink}.push_i64(#{code})" }

    # Splits CSRF markers out of probed output: ["text", index, "text", ...].
    def split_csrf(html, log)
      html.split(/borcsrf(\d+)z/).each_with_index.map { |x, i| i.odd? ? log[x.to_i] : x }
    end

    def path_code(parts, codes)
      return Bor.str(parts.join) if parts.none?(Hole)
      '"' + parts.map { |p| p.is_a?(String) ? Bor.str(p)[1..-2] : "${#{codes.fetch(p.arg)}}" }.join + '"'
    end

    # A real, persisted record that only differs by id.
    def stand_in(klass, id) = klass.instantiate(klass.new.attributes.merge("id" => id))

    def record_path(v, n)
      klass = v.type[1]
      parts = Probe.template(1, ints: [true]) { |(id)| @view.polymorphic_path(stand_in(klass, id)) }
      V.new(:str, path_code(parts, ["#{v.code}.id()"]))
    end

    def route_helper(n)
      a = args(n)
      no "route helper options", n if a.any? { |v| v.const.is_a?(Hash) || v.type == [:hash] }
      if a.all?(&:const?)
        p = @view.public_send(n.name, *a.map(&:const))
        return n.name.end_with?("_url") ? V.new(:str, "\"${cx.base}#{Bor.str(p.delete_prefix("http://borhost.test"))[1..]}") : const(p)
      end
      no "route helper argument", n unless a.all? { |v| v.rec? || v.type == :int }
      parts = Probe.template(a.size, ints: a.map { true }) { |ids| @view.public_send(n.name, *a.each_with_index.map { |v, i| v.rec? ? stand_in(v.type[1], ids[i]) : ids[i] }) }
      parts = parts.map { |p| p.is_a?(String) ? p.sub("http://borhost.test", "") : p }.reject { |p| p == "" } if (url = n.name.end_with?("_url"))
      code = path_code(parts, a.map { |v| v.rec? ? "#{v.code}.id()" : v.code })
      V.new(:str, url ? "\"${cx.base}#{code[1..]}" : code)
    end

    def optional_leaf(a) = a.lazy.filter_map { |v| v.opt? ? v : v.type == [:hash] ? optional_leaf(v.extra.values) : nil }.first

    def swap(a, old, new) = a.map { |v| v.equal?(old) ? new : v.type == [:hash] ? hash_of(v.extra.keys.zip(swap(v.extra.values, old, new)).to_h) : v }

    def hash_of(h) = h.values.all?(&:const?) ? const(h.transform_values(&:const)) : V.new([:hash], nil, nil, h)

    # Any pure helper: real output, with holes for run-time arguments.
    # The block, if given, is what to call instead of a view helper.
    def helper(n, a = nil, &target)
      no "helper with a block", n if n.block
      a ||= args(n)
      target ||= ->(m, *x, **o) { @view.public_send(m, *x, **o) }
      if (at = optional_leaf(a))
        flag = truth(at, n)
        return V.new(:html, nil, nil, -> { branch(flag, -> { show(helper(n, swap(a, at, sure(at)), &target), n) }, -> { show(helper(n, swap(a, at, const(nil)), &target), n) }) })
      end
      leaves, ints, codes = [], [], []
      shape = lambda do |v|
        next ->(_) { v.const } if v.const?
        if v.type == [:hash]
          h = v.extra.transform_values(&shape)
          next ->(vals) { h.transform_values { |f| f.(vals) } }
        end
        i = leaves.size
        leaves << v
        case v.type
        in :int then ints[i] = true; codes[i] = int_text(v.code); ->(vals) { vals[i] }
        in :str then codes[i] = v.code; ->(vals) { vals[i] }
        in [:rec, k] then ints[i] = true; codes[i] = int_text("#{v.code}.id()"); ->(vals) { stand_in(k, vals[i]) }
        else no "#{n.name} with a value that may be nil", n
        end
      end
      build = a.map(&shape)
      kw = n.arguments&.arguments&.last.is_a?(Prism::KeywordHashNode)
      run = lambda do |vals|
        real = build.map { |f| f.(vals) }
        opts = kw ? real.pop : {}
        @app.csrf_log.clear
        target.call(n.name, *real, **opts).to_s
      end
      if leaves.empty?
        before = @view.controller.response.headers["link"].to_s
        out = run.([])
        links = @view.controller.response.headers["link"].to_s.delete_prefix(before).delete_prefix(",").strip
        log = @app.csrf_log.dup
        raw = out.html_safe? || a.empty? || out.start_with?("<")
        return V.new(:html, nil, nil, -> { line "cx.link(#{Bor.str(links)})" if links != ""; emit_csrf(split_csrf(out, log), {}) }) if raw || log.any?
        return const(out)
      end
      parts = Probe.template(leaves.size, ints: ints) { |vals| run.(vals) }
      log = @app.csrf_log.map(&:dup)
      sample = build.map { |f| f.(Array.new(leaves.size) { |i| ints[i] ? 7 : "w" }) }
      opts = kw ? sample.pop : {}
      unless target.call(n.name, *sample, **opts).html_safe?
        no "#{n.name} encodes its text", n unless parts.grep(Hole).all? { |h| h.enc == :raw }
        return V.new(:str, path_code(parts, leaves.map { |v| v.rec? ? "#{v.code}.id()" : v.code }))
      end
      V.new(:html, nil, nil, -> { csrf_pieces(parts, codes, leaves) })
    end

    # Probed output may hold forms: `borcsrfNz` marks a token whose action is the form's own.
    def csrf_pieces(parts, codes, leaves)
      ids = leaves.map { |v| v.rec? ? "#{v.code}.id()" : v.code }
      joined = parts.map { |p| p.is_a?(String) ? p : "\u0001#{p.arg}\u0002#{p.enc}\u0003" }.join
      action = joined[/action="([^"]*)"/, 1]
      verb = joined[/name="_method" value="(\w+)"/, 1] || joined[/<form[^>]*method="(\w+)"/, 1]
      joined.split(/(borcsrf\d+z|\u0001\d+\u0002\w+\u0003)/).each do |x|
        case x
        when /\Aborcsrf/ then line "#{@sink}.push_str(cx.csrf_form(#{path_code(action.split(/(\u0001\d+\u0002\w+\u0003)/).reject(&:empty?).map { |y| y =~ /\A\u0001(\d+)/ ? Hole.new($1.to_i) : CGI.unescapeHTML(y) }, ids)}, #{Bor.str(verb)})?)"
        when /\A\u0001(\d+)\u0002(\w+)/ then pieces([Hole.new($1.to_i, $2.to_sym)], codes)
        else text(x)
        end
      end
    end

    def emit_csrf(parts, _)
      parts.each { |p| p.is_a?(String) ? text(p) : line("#{@sink}.push_str(#{p[:action] ? "cx.csrf_form(#{Bor.str(p[:action])}, #{Bor.str(p[:method].to_s.downcase)})?" : "cx.csrf_global()?"})") }
    end

    def csrf_meta
      @app.csrf_log.clear
      html = @view.csrf_meta_tags.to_s
      V.new(:html, nil, nil, -> { emit_csrf(html.split(/borcsrf\d+z/, -1).flat_map { |x| [x, {}] }[0..-2], {}) })
    end

    def pluralize(n)
      a = args(n)
      no "pluralize arguments", n unless a[0].type == :int && a[1..].all?(&:const?)
      return helper(n) if a[0].const?
      one, many = [1, 2].map { |i| @view.pluralize(i, *a[1..].map(&:const)).delete_prefix("#{i} ") }
      V.new(:str, "\"${#{a[0].code}} ${if #{a[0].code} == 1 { #{Bor.str(one)} } else { #{Bor.str(many)} }}\"")
    end

    # ---------- forms ----------

    def form_with(n)
      _, o = options(n)
      rec = o[:model]
      return plain_form(n, o) unless rec
      no "form_with without a model record", n unless rec.rec? && n.block.is_a?(Prism::BlockNode) && (o.values - [rec]).all?(&:const?)
      extra = o.reject { |k, _| k == :model }.transform_values(&:const)
      klass = rec.type[1]
      param = n.block.parameters&.parameters&.requireds&.first&.name or no("form block without a parameter", n)
      V.new(:html, nil, nil, lambda do
        open_close = lambda do |saved|
          ints = [true]
          Probe.template(1, ints: ints) { |(id)| @app.csrf_log.clear; @view.form_with(model: saved ? stand_in(klass, id) : klass.new, **extra) { |_| "borbody".html_safe }.to_s }
        end
        halves = [true, false].to_h do |saved|
          parts = open_close.(saved)
          at = parts.index { |p| p.is_a?(String) && p.include?("borbody") }
          b, c = parts[at].split("borbody", -1)
          [saved, [parts[0...at] + [b], [c] + parts[at + 1..]]]
        end
        codes, leaves = [int_text("#{rec.code}.id()")], [rec]
        branch("#{rec.code}.saved", -> { csrf_pieces(halves[true][0], codes, leaves) }, -> { csrf_pieces(halves[false][0], codes, leaves) })
        keep = @env[param]
        @env[param] = V.new([:form, klass], rec.code, nil, extra)
        statements(n.block.body)
        flush
        keep ? @env[param] = keep : @env.delete(param)
        no "form that closes differently for saved records", n unless halves[true][1] == halves[false][1]
        pieces(halves[true][1], codes)
      end)
    end

    # form_with url: ..., with no record behind it.
    def plain_form(n, o)
      no "form_with options known only at run time", n unless o.values.all?(&:const?) && n.block.is_a?(Prism::BlockNode)
      o = o.transform_values(&:const)
      param = n.block.parameters&.parameters&.requireds&.first&.name or no("form block without a parameter", n)
      @app.csrf_log.clear
      html = @view.form_with(**o) { |_| "borbody".html_safe }.to_s
      log = @app.csrf_log.dup
      top, bottom = html.split("borbody", -1)
      V.new(:html, nil, nil, lambda do
        emit_csrf(split_csrf(top, log), {})
        keep = @env[param]
        @env[param] = V.new([:form, nil], nil, nil, o)
        statements(n.block.body)
        text(bottom)
        keep ? @env[param] = keep : @env.delete(param)
      end)
    end

    TEXT_FIELDS = %i[text_field text_area textarea number_field email_field telephone_field phone_field url_field search_field hidden_field password_field].freeze

    def form_call(f, n)
      if f.type[1].nil?
        return helper(n) { |m, *a, **o| out = nil; @view.form_with(**f.extra) { |b| out = b.public_send(m, *a, **o); "" }; out }
      end
      klass, rec, m = f.type[1], f.code, model(f.type[1])
      a = args(n)
      no "form helper with a block or run-time options", n unless n.block.nil? && a.all?(&:const?)
      a = a.map(&:const)
      kw = a.last.is_a?(Hash) ? a.pop : {}
      render = lambda do |obj|
        out = nil
        @view.form_with(model: obj, **f.extra) { |b| out = b.public_send(n.name, *a, **kw).to_s; "" }
        out
      end
      bad = lambda do |obj|
        obj.errors.add(a[0], "is bad")
        obj
      end
      case n.name
      when :submit, :button
        news, saved = render.(klass.new), render.(stand_in(klass, 918_273_645))
        no "submit text depends on the record", n if saved.include?("918273645")
        V.new(:html, nil, nil, -> { news == saved ? text(news) : branch("#{rec}.saved", -> { text(saved) }, -> { text(news) }) })
      when :label
        no "label for something that is not a column", n unless m.kind(a[0])
        fine, wrong = render.(klass.new), render.(bad.(klass.new))
        V.new(:html, nil, nil, -> { error_branch(rec, a[0], fine, wrong) })
      when *TEXT_FIELDS
        k = m.kind(a[0])
        no "#{n.name} for #{a[0]}", n if k.nil? || k == :time || k == :bool
        with = ->(value, wrong) { o = klass.new; o.public_send("#{a[0]}=", value); wrong ? bad.(o) : o }
        shapes = [false, true].map do |wrong|
          none = render.(with.(nil, wrong))
          some = Probe.template(1) { |(s)| render.(with.(s, wrong)) } unless n.name == :password_field
          [none, some || [none]]
        end
        t = fresh(:shown)
        V.new(:html, nil, nil, lambda do
          line "let #{t} = #{rec}.form_#{Bor.id(a[0].to_s)}()"
          draw = lambda do |(none, some)|
            branch("#{t} is .Some(_)", -> { pieces(some, ["(#{t} ?? \"\")"]) }, -> { text(none) })
          end
          shapes[0] == shapes[1] ? draw.(shapes[0]) : branch("#{rec}.has_error(#{Bor.str(a[0])})", -> { draw.(shapes[1]) }, -> { draw.(shapes[0]) })
        end)
      when :checkbox, :check_box
        no "checkbox for a column that is not boolean", n unless m.kind(a[0]) == :bool
        shapes = [false, true].map { |wrong| [true, false, nil].map { |v| o = klass.new; o.public_send("#{a[0]}=", v); render.(wrong ? bad.(o) : o) } }
        no "checkbox draws nil and false differently", n if shapes.any? { |_, no_, nil_| no_ != nil_ }
        V.new(:html, nil, nil, lambda do
          draw = ->((yes, off, _)) { branch("(#{rec}.row.#{Bor.id(a[0].to_s)} ?? false)", -> { text(yes) }, -> { text(off) }) }
          shapes[0] == shapes[1] ? draw.(shapes[0]) : branch("#{rec}.has_error(#{Bor.str(a[0])})", -> { draw.(shapes[1]) }, -> { draw.(shapes[0]) })
        end)
      else no "form.#{n.name}", n
      end
    end

    def error_branch(rec, attr, fine, wrong)
      return text(fine) if fine == wrong
      branch("#{rec}.has_error(#{Bor.str(attr)})", -> { text(wrong) }, -> { text(fine) })
    end
  end
end
