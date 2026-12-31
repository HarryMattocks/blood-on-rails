# frozen_string_literal: true
# A constant list of objects that never change, each holding what the program cannot keep in a row: a pattern, a
# range with an open end.
#
#   ALL = [...].map { Team.new(name:, nickname: /\b#{nick}\b/i, seasons: 2025..) }.freeze
#   ALL.find { side.match?(_1.nickname) }      ALL.select { _1.seasons.cover?(year) }
#
# The list is written in the constant, so each thing in it is known while compiling, and with it what it holds. A
# block that asks a thing for such a field does not compile for "one of them, known when the page runs"; it does for
# each of them in turn. So find, select, reject, any?, all?, none?, count and find_index over such a list are written
# out thing by thing, in the list's order and stopping where Ruby stops; what comes out is a value like any other
# (one of the objects or nil, a list of them, yes or no, a number). each, map and their kin are done that way in
# hashes.rb already. Only a block that asks for such a field by name is gone through here; any other is a loop.
module Bor
  module Known
    ONE_BY_ONE = %i[find detect select filter reject any? all? none? count find_index].freeze
    PLAIN_THINGS = %i[int float str sym safe bool].freeze
    def list_call(me, n, args, used)
      # games.none?(slot), any?(x), all?(x), one?(x) with a plain value: how many of the list are that value.
      if %i[any? none? all? one?].include?(n.name) && n.block.nil? && args.size == 1 && !args[0].is_a?(Prism::KeywordHashNode) && !args[0].is_a?(Prism::SplatNode) &&
         me.type.is_a?(Array) && me.type[0] == :arr && PLAIN_THINGS.include?(bare(me.type[1]))
        code, x = lines { settle(expr(args[0])) }
        if PLAIN_THINGS.include?(bare(x.type)) || x.type == :nil
          splice(code)
          x = held(x)
          hits, all = tmp, tmp
          emit "let #{hits}: i64 = 0"
          emit "let #{all}: i64 = 0"
          walk(me) { |y| emit "#{all} += 1"; emit "if #{equal(y, x, false).code} { #{hits} += 1 }" }
          return V.new({ any?: "(#{hits} > 0)", none?: "(#{hits} == 0)", all?: "(#{hits} == #{all})", one?: "(#{hits} == 1)" }[n.name], :bool)
        end
      end
      vs = me.parts && me.parts[0] == :list ? me.parts[1] : nil
      mine = n.block.is_a?(Prism::BlockNode) && args.empty? && ONE_BY_ONE.include?(n.name) && vs && vs.size.between?(1, 32) &&
             vs.all? { |v| v.lit && v.type.is_a?(Array) && v.type[0] == :inst } && vs.any? { |v| holds_more?(v.type[1]) }
      return super unless mine && asks_more?(n.block, vs.map { _1.type[1] }.uniq)
      one_by_one(vs, blk_of(n.block), n)
    end
    # Whether the block asks for such a field by its name (`_1.nickname`): then it is gone through thing by thing.
    # A refusal inside a block only makes that branch Rails', so it cannot be tried the usual way first.
    def asks_more?(node, classes)
      names = (@unheld || {}).keys.select { |c, _| classes.include?(c) }.map { |_, f| f.to_s.delete_prefix("@").to_sym }
      seen = ->(x) { x.is_a?(Prism::CallNode) && names.include?(x.name) && x.receiver && x.arguments.nil? || x.compact_child_nodes.any?(&seen) }
      seen.(node)
    end
    # A constant list of modules or classes (`ALL = [ Stakes, Meeting, Streak ].freeze`): a list only the compiler
    # holds, gone through thing by thing wherever it is used (`ALL.flat_map { |rule| rule.call(x) }`).
    def from_ruby(x)
      v = super
      return v if v || !x.is_a?(Array) || x.empty? || x.size > 64 || x.none?(Module)
      vs = x.map { |e| e.is_a?(Module) ? V.new(nil, [:class, e]) : from_ruby(e) }
      vs.all? ? V.new(nil, [:arr, :mixed], nil, [:list, vs]) : nil
    end
    # Two such objects are the same when all their values are (a Data, a Struct): told by what a row holds, which
    # nearly always differs (a name). Two that agree in all of that and are not one object would be told apart by
    # the pattern or the range alone, which only Ruby can compare: Rails' then.
    def eq_fn(c)
      return super unless holds_more?(c)
      name = "o_eq_#{flat(c)}"
      key = [:model, name]
      return name if @fns.key?(key)
      t = [:inst, c]
      function(key, name, args: { a: t, b: t }, file: @app.rel(Object.const_source_location(c)[0]), mod: klass(t), kind: :module) do
        emit "if v_a == v_b { return true }"
        members(klass(t)).each do |m|
          next if @unheld.key?([c, :"@#{m}"])
          emit "if !(#{equal(get_field(V.new("v_a", t), :"@#{m}"), get_field(V.new("v_b", t), :"@#{m}"), false).code}) { return false }"
        end
        emit "if true { fail cx.rt.elsewhere(#{q("two of #{c} alike in all but what only Ruby can compare")}) }"
        learn([:ret, key], :bool)
        V.new("true", :bool)
      end
      name
    end
    # ua = PsaNative::UserAgent; ua::MEDIA_MARKER: a constant asked of a module that a local name stands for.
    def on_constant_path_node(n)
      p = n.parent
      if p.is_a?(Prism::LocalVariableReadNode) && (v = @fn.vars[p.name]) && v.type.is_a?(Array) && v.type[0] == :class && v.type[1].is_a?(Module) && v.type[1].const_defined?(n.name)
        x = v.type[1].const_get(n.name)
        return V.new(nil, [:class, x]) if x.is_a?(Module)
        nope("the constant #{v.type[1]}::#{n.name}, whose value may change where the app is served", n) if @app.varies?(n.name.to_s, v.type[1])
        return from_ruby(x) || nope("the constant #{v.type[1]}::#{n.name} (#{x.class})", n)
      end
      super
    end
    # 3.ordinalize => "3rd", 3.ordinal => "rd": Active Support asks the language (number.nth.ordinals), and English's
    # answer is its own rule. Written out where the language's answer is that rule (asked of it for 0 to 299 and
    # checked to be Active Support's own); a language with a rule of its own is Rails'.
    def int_call(me, n, args, used)
      return super unless %i[ordinalize ordinal].include?(n.name) && args.empty? && n.block.nil? && me.type == :int
      me = held(me)
      english = ->(i) { a = i.abs; (11..13).cover?(a % 100) ? "th" : { 1 => "st", 2 => "nd", 3 => "rd" }.fetch(a % 10, "th") }
      suffix = by_lang do
        rule = I18n.t(:"number.nth.ordinals", locale: t_lang, resolve: false, default: nil)
        own = rule.respond_to?(:source_location) && rule.source_location && rule.source_location[0].to_s.include?("active_support/locale/en")
        same = own && I18n.with_locale(t_lang) { (-120..299).all? { |i| ActiveSupport::Inflector.ordinal(i) == english.(i) && ActiveSupport::Inflector.ordinalize(i) == "#{i}#{english.(i)}" } }
        nope("ordinals in #{t_lang}, which has a rule of its own", n) unless same
        a = tmp
        emit "let #{a}: i64 = if #{me.code} < 0 { 0 - #{me.code} } else { #{me.code} }"
        hold("(if #{a} % 100 >= 11 && #{a} % 100 <= 13 { #{text("th")} } else if #{a} % 10 == 1 { #{text("st")} } else if #{a} % 10 == 2 { #{text("nd")} } else if #{a} % 10 == 3 { #{text("rd")} } else { #{text("th")} })", :str)
      end
      n.name == :ordinal ? suffix : V.new(nil, :str, nil, [me, suffix])
    end
    # Whether objects of this class hold something no row can.
    def holds_more?(c) = (@unheld || {}).any? { |(k, _), _| k == c }

    def one_by_one(vs, blk, n)
      # What the block says of one thing: the lines that work it out, and the condition.
      asked = ->(x) { lines { @fn.depth += 1; t = truth(settle(call_block(blk, [x]))); @fn.depth -= 1; t } }
      case n.name
      when :any?, :all?, :none?
        r = tmp
        emit "let #{r} = #{n.name != :any?}"
        vs.each do |x|
          code, c = asked.(x)
          emit "if #{r} == #{n.name != :any?} {"
          splice(code)
          emit "if #{n.name == :all? ? "!(#{c})" : c} { #{r} = #{n.name == :any?} }"
          emit "}"
        end
        V.new(r, :bool)
      when :count
        r = tmp
        emit "let #{r}: i64 = 0"
        vs.each { |x| code, c = asked.(x); splice(code); emit "if #{c} { #{r} += 1 }" }
        V.new(r, :int)
      when :find, :detect, :find_index
        t = n.name == :find_index ? :int : vs.map(&:type).reduce { |a, b| join(a, b) }
        r = tmp
        emit "let #{r}: #{blood([:opt, t])} = .None"
        vs.each_with_index do |x, i|
          code, c = asked.(x)
          emit "if !(#{r}.is_some()) {"
          splice(code)
          emit "if #{c} { #{r} = #{coerce(n.name == :find_index ? from_ruby(i) : x, [:opt, t]).code} }"
          emit "}"
        end
        V.new(r, [:opt, t])
      else
        list, code = gather do |add|
          vs.each do |x|
            body, c = asked.(x)
            splice(body)
            emit "if #{n.name == :reject ? "!(#{c})" : c} {"
            add.(x)
            emit "}"
          end
        end
        splice(code)
        list
      end
    end
  end
  class Compiler
    prepend Known
  end
end
