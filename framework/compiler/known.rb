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
      return V.new(nil, :kls_hash, x) if v.nil? && x.is_a?(Hash) && x.any? && x.size <= 32 && x.values.all?(Module) && x.keys.all? { _1.is_a?(String) || _1.is_a?(Symbol) } && x.frozen?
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
    # kit = Tools::Kit; kit::MARK: a constant asked of a module that a local name stands for.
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
    # render("card", video:, **card_locals(video)), where the helper gives one of several hashes written in it
    # ({ event: }, { event:, sub: }, ...): which of them is known when the page runs, by the names it has. The
    # partial is called once for each shape the helper can give, with those names, and the one that fits is taken.
    def write_tag_render(n, args, block)
      kw = args.last
      splats = kw.is_a?(Prism::KeywordHashNode) ? kw.elements.grep(Prism::AssocSplatNode) : []
      return super unless splats.size == 1 && splats[0].value && view? && (shapes = hash_shapes(splats[0].value)) && shapes.size.between?(2, 12)
      code, h = lines { settle(expr(splats[0].value)) }
      return super unless h.type.is_a?(Array) && h.type[0] == :hash && h.type[1] == :sym
      splice(code)
      h = held(h)
      at = splats[0].value
      asked = ->(src) { expr(Prism.parse(src).value.statements.body[0].copy(receiver: given(h, at))) }
      size = held(settle(asked.("x.size")))
      # Which names it has is asked once, before the choice.
      there = shapes.flatten.uniq.to_h { |k| [k, held(settle(asked.("x.key?(:#{k})"))).code] }
      shapes.sort_by { -_1.size }.each_with_index do |keys, i|
        emit "#{"} else " if i.positive?}if #{[ "#{size.code} == #{keys.size}", *keys.map { there[_1] } ].join(" && ")} {"
        made = keys.empty? ? [] : Prism.parse("f(#{keys.map { "#{_1}: 0" }.join(", ")})").value.statements.body[0].arguments.arguments[0].elements
        made = made.zip(keys).map { |e, k| e.copy(value: given(settle(asked.("x.fetch(:#{k})")), at)) }
        rest = kw.elements - splats
        super(n, [*args[0..-2], kw.copy(elements: rest + made)], block)
      end
      emit "} else { fail cx.rt.elsewhere(#{q("locals of a shape the helper is not seen to give (#{where_now})")}) }"
      Ruby::NIL
    end
    # The names of each hash a helper can give, when every way out of it is a hash written with plain names, or
    # another such helper; nil when it is not so.
    def hash_shapes(node, depth = 0)
      return nil unless depth < 5 && node.is_a?(Prism::CallNode) && node.receiver.nil? && node.block.nil? && @fn.raw_cls
      c = Object.const_get(@fn.raw_cls)
      d = (c._helper_methods.include?(node.name) && @app.find_def(c, node.name)) || @app.find_def(c._helpers, node.name) or return nil
      outs = []
      tails = lambda do |x|
        case x
        when nil then outs << nil
        when Prism::StatementsNode then tails.(x.body.last)
        when Prism::ParenthesesNode, Prism::BeginNode then tails.(x.is_a?(Prism::BeginNode) ? x.statements : x.body)
        when Prism::IfNode then tails.(x.statements); tails.(x.subsequent)
        when Prism::UnlessNode then tails.(x.statements); tails.(x.else_clause)
        when Prism::ElseNode then tails.(x.statements)
        when Prism::ReturnNode then outs << (x.arguments&.arguments&.size == 1 ? x.arguments.arguments[0] : nil)
        else outs << x
        end
      end
      returns = lambda do |x|
        next if x.nil? || x.is_a?(Prism::DefNode) || x.is_a?(Prism::LambdaNode)
        outs << (x.arguments&.arguments&.size == 1 ? x.arguments.arguments[0] : nil) if x.is_a?(Prism::ReturnNode)
        x.compact_child_nodes.each(&returns)
      end
      body = d.node.body
      tails.(body)
      returns.(body) if body
      shapes = outs.uniq.flat_map do |x|
        x = x.body.body[0] while x.is_a?(Prism::ParenthesesNode) && x.body.is_a?(Prism::StatementsNode) && x.body.body.size == 1
        if x.is_a?(Prism::HashNode) && x.elements.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) }
          [x.elements.map { _1.key.unescaped.to_sym }]
        elsif x.is_a?(Prism::IfNode) && x.subsequent
          # a choice written in one line: either side
          inner = [x.statements, x.subsequent].map { |b| b = b.statements if b.is_a?(Prism::ElseNode); b&.body&.size == 1 ? b.body[0] : nil }
          got = inner.map { |y| y.is_a?(Prism::HashNode) && y.elements.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) } ? y.elements.map { _1.key.unescaped.to_sym } : (return nil) }
          got
        else
          hash_shapes(x, depth + 1) || (return nil)
        end
      end
      shapes.uniq(&:sort)
    end
    # A piece of a query put together with Arel from nothing but what is written there (constants, names, texts):
    #
    #   watched = Stat.where(kind: "Video").group(:content_id).select(:content_id, Arel.sql(VIEWS)).arel.as("watched")
    #   videos = Video.arel_table
    #   rel.joins(videos.join(watched, Arel::Nodes::OuterJoin).on(watched[:content_id].eq(videos[:id])).join_sources)
    #
    # Nothing of the request is in it, so it is the same for every request: Arel itself puts it together while
    # compiling, and the join is the SQL Arel writes for it (relations.rb arel_sql: no connection is asked). Only what
    # builds a query is asked of Arel (BUILDS), nothing that would run one; and the model's own part (where of plain
    # values, group, select) is made from its table as db/schema.rb has it, not by Active Record.
    BUILDS = %i[where not group select order reorder distinct having from arel as arel_table join outer_join on eq not_eq gt gteq lt lteq and or [] join_sources desc asc project sql].freeze
    NOT_BUILT = Object.new.freeze
    Asked = Struct.new(:model, :table, :wheres, :groups, :picks)
    # A query turned into Arel (`.arel`) is where this begins; a table and its columns (arel_table[:name]) are
    # relations.rb's, and what is made here is held as those are (:arel).
    def arel_mentioned?(x, names = false)
      return false if x.nil?
      return true if x.is_a?(Prism::CallNode) && x.name == :arel && x.receiver
      return true if names && x.is_a?(Prism::LocalVariableReadNode) && @fn.vars[x.name]&.type == :arel
      x.compact_child_nodes.any? { arel_mentioned?(_1, names) }
    end
    def built_arel(node) = catch(:not_built) { arel_at(node) }
    def arel_at(x)
      no = -> { throw :not_built, NOT_BUILT }
      case x
      when Prism::StringNode then x.unescaped
      when Prism::SymbolNode then x.unescaped.to_sym
      when Prism::IntegerNode then x.value
      when Prism::TrueNode then true
      when Prism::FalseNode then false
      when Prism::NilNode then nil
      when Prism::ParenthesesNode then x.body.is_a?(Prism::StatementsNode) && x.body.body.size == 1 ? arel_at(x.body.body[0]) : no.()
      when Prism::ArrayNode then x.elements.map { arel_at(_1) }
      when Prism::ConstantReadNode, Prism::ConstantPathNode
        name = x.slice.delete_prefix("::")
        v = @app.const(name, x.slice.start_with?("::") ? nil : @fn.mod)
        no.() if v.nil?
        unless v.is_a?(Module)
          owner = name.include?("::") ? @app.const(name.rpartition("::")[0], @fn.mod) : @fn.mod
          no.() if @app.varies?(name.rpartition("::")[2], owner) || !(v.is_a?(String) || v.is_a?(Symbol) || v.is_a?(Integer))
        end
        v
      when Prism::LocalVariableReadNode
        v = @fn.vars[x.name]
        v && v.type == :arel && !v.lit.nil? ? v.lit : no.()
      when Prism::CallNode
        no.() if x.block || x.safe_navigation? || x.receiver.nil? || !BUILDS.include?(x.name)
        recv = arel_at(x.receiver)
        model = recv.is_a?(Class) && recv < ActiveRecord::Base
        builder = recv == Arel || model || recv.is_a?(Asked) || recv.is_a?(Arel::Nodes::Node) || recv.is_a?(Arel::Table) || recv.is_a?(Arel::TreeManager) || recv.is_a?(Arel::Attributes::Attribute)
        no.() unless builder && (x.name != :sql || recv == Arel)
        args = x.arguments&.arguments || []
        named = args.grep(Prism::KeywordHashNode)
        no.() if named.size > 1 || args.any? { _1.is_a?(Prism::SplatNode) || _1.is_a?(Prism::BlockArgumentNode) }
        pos = (args - named).map { arel_at(_1) }
        kw = named[0]&.elements&.to_h { |e| e.is_a?(Prism::AssocNode) && e.key.is_a?(Prism::SymbolNode) ? [e.key.unescaped.to_sym, arel_at(e.value)] : no.() }
        # A model's query is put together here from its table in db/schema.rb: no database is asked, as none may be
        # there where the app is built.
        if model || recv.is_a?(Asked)
          q = model ? Asked.new(recv, Arel::Table.new(@app.table(recv.name)), [], [], []) : recv.dup.tap { |d| d.wheres, d.groups, d.picks = d.wheres.dup, d.groups.dup, d.picks.dup }
          return q.table if model && x.name == :arel_table && args.empty?
          no.() if q.model.default_scopes.any? || (model && !%i[where group select].include?(x.name))
          plain = ->(name) { k = cols(q.model.name).find { _1.name == name.to_s }; k && %i[int str bool].include?(k.type) && !q.model.defined_enums.key?(name.to_s) ? q.table[name.to_sym] : no.() }
          case x.name
          when :where
            no.() unless pos.empty? && kw && kw.values.all? { |v| v.is_a?(String) || v.is_a?(Integer) || v == true || v == false || v.nil? }
            kw.each { |k, v| q.wheres << plain.(k).eq(v) }
          when :group then pos.each { |g| q.groups << (g.is_a?(Symbol) ? plain.(g) : no.()) }; no.() if kw || pos.empty?
          when :select then pos.each { |g| q.picks << (g.is_a?(Symbol) ? plain.(g) : g.is_a?(Arel::Nodes::SqlLiteral) ? g : no.()) }; no.() if kw || pos.empty?
          when :arel
            no.() unless args.empty?
            m = q.table.project(*(q.picks.empty? ? [q.table[Arel.star]] : q.picks))
            q.wheres.each { m.where(_1) }
            m.group(*q.groups) if q.groups.any?
            return m
          else no.()
          end
          return q
        end
        begin
          kw ? recv.public_send(x.name, *pos, **kw) : recv.public_send(x.name, *pos)
        rescue StandardError
          no.()
        end
      else no.()
      end
    end
    # The test and the two sides of a receiver written `(test ? a : b)`, when a and b are of kinds that do not join.
    def two_sided(n)
      r = n.receiver
      r = r.body.body[0] while r.is_a?(Prism::ParenthesesNode) && r.body.is_a?(Prism::StatementsNode) && r.body.body.size == 1
      return nil unless r.is_a?(Prism::IfNode) && !n.safe_navigation? && r.statements&.body&.size == 1
      other = r.respond_to?(:subsequent) ? r.subsequent : r.consequent
      return nil unless other.is_a?(Prism::ElseNode) && other.statements&.body&.size == 1
      sides = [r.statements.body[0], other.statements.body[0]]
      kinds = sides.map { |x| (lines { expr(x) }[1].type rescue (return nil)) }
      begin
        join(*kinds)
        nil
      rescue Unsupported
        [r.predicate, *sides]
      end
    end
    def arel_piece?(r) = r.is_a?(Arel::Nodes::Node) || r.is_a?(Arel::Table) || r.is_a?(Arel::TreeManager) || r.is_a?(Arel::Attributes::Attribute) || (r.is_a?(Array) && r.any? && r.all?(Arel::Nodes::Node))
    def on_call_node(n, used: true)
      if BUILDS.include?(n.name) && n.receiver && arel_mentioned?(n) && !(r = built_arel(n)).equal?(NOT_BUILT) && arel_piece?(r)
        return V.new(nil, :arel, r)
      end
      # (test ? some.scope : SomeClass).find(x): where the two sides cannot be one value (a relation and a class), the
      # call is made of each in its own arm, and what they give is joined.
      if (two = two_sided(n))
        test, yes, no = two
        args = n.arguments&.arguments || []
        of = ->(side) { Thunk.new(-> { me = expr(side); typed_call(me, n, args, used) || nope("`#{n.name}` on #{show(me.type)}", n) }, n.location) }
        return branch(-> { truth(expr(test)) }, of[yes], of[no], used)
      end
      # list.sort_by.with_index { |x, i| ... } (and select, reject, min_by, max_by so): each thing with its place, asked
      # as each_with_index asks, and the things alone given back.
      if n.name == :with_index && n.block.is_a?(Prism::BlockNode) && n.arguments.nil? && (by = n.receiver).is_a?(Prism::CallNode) && by.block.nil? && by.arguments.nil? && by.receiver &&
         (tail = { sort_by: ".map(&:first)", select: ".map(&:first)", filter: ".map(&:first)", reject: ".map(&:first)", min_by: "&.first", max_by: "&.first" }[by.name]) && !by.safe_navigation?
        shape = Prism.parse("x.each_with_index.#{by.name}#{tail}").value.statements.body[0]
        inner = shape.receiver
        made = shape.copy(receiver: inner.copy(block: n.block, receiver: inner.receiver.copy(receiver: by.receiver)))
        return on_call_node(made, used:)
      end
      a = n.arguments&.arguments
      # x.is_a?(kind) where the kind is one of the classes of a hash of classes, known when the page runs: each class
      # in turn, by the place the value has among them.
      if %i[is_a? kind_of? instance_of?].include?(n.name) && a&.size == 1 && n.block.nil? && n.receiver && !n.safe_navigation? &&
         !a[0].is_a?(Prism::ConstantReadNode) && !a[0].is_a?(Prism::ConstantPathNode) && !(a[0].respond_to?(:type) && a[0].type == :given_node)
        code, k = lines { settle(expr(a[0])) }
        if kls?(bare(k.type))
          splice(code)
          k = held(k)
          me = expr(n.receiver)
          me = held(settle(me)) unless static?(me)
          x = opt?(k.type) ? tmp : k.code
          emit "let .Some(#{x}) = #{k.code} else { fail cx.rt.raise(.Error, \"class or module required\") }" if opt?(k.type)
          out = tmp
          emit "let #{out} = false"
          (@kls_ids || {}).keys.each_with_index do |m, i|
            emit "#{"} else " if i.positive?}if #{x} == #{kls_id(m)} {"
            asked = n.copy(receiver: given(me, n.receiver), arguments: n.arguments.copy(arguments: [given(V.new(nil, [:class, m]), a[0])]))
            emit "#{out} = #{truth(settle(on_call_node(asked, used: true)))}"
          end
          # A class that became such a value after this line was written.
          emit "} else { fail cx.rt.elsewhere(\"is_a? of a class this line does not know\") }"
          return V.new(out, :bool)
        end
      end
      # (by[key] ||= []) << thing: the empty list is one of such things, so that the hash can hold lists of them.
      if n.name == :<< && a&.size == 1 && n.block.nil? && (p = n.receiver).is_a?(Prism::ParenthesesNode) && p.body.is_a?(Prism::StatementsNode) && p.body.body.size == 1 &&
         (w = p.body.body[0]).is_a?(Prism::IndexOrWriteNode) && w.value.is_a?(Prism::ArrayNode) && w.value.elements.empty? && !(@typed_empties ||= {}.compare_by_identity)[n]
        _, v = lines { settle(expr(a[0])) }
        t = v.type
        if !static?(v) && !%i[nil never options].include?(t) && !(t.is_a?(Array) && t[0] == :arr && t[1] == :nil)
          empty = given(V.new("#{arrays(t)}_new([])", [:arr, t]), w.value)
          made = n.copy(receiver: p.copy(body: p.body.copy(body: [w.copy(value: empty)])))
          @typed_empties[made] = true
          return on_call_node(made, used:)
        end
      end
      if n.name == :joins && n.receiver && n.block.nil? && a&.size == 1 && arel_mentioned?(a[0], true) && !(r = built_arel(a[0])).equal?(NOT_BUILT) && r.is_a?(Array) && r.any? && r.all?(Arel::Nodes::Join)
        sql = r.map { |j| arel_sql(j) }.join(" ")
        return super(n.copy(arguments: n.arguments.copy(arguments: [given(from_ruby(sql), a[0])])), used:)
      end
      super
    end
    # An empty list written out ([]) beside lists of things, where one value may be any of several kinds (the parts
    # of a cache key): it is an empty list of the first such kind, and reads the same as any empty list.
    def coerce(v, t, node = nil)
      # A class written out, where one of a hash's classes is held: its place among them.
      k = opt?(t) ? t[1] : t
      if kls?(k) && v.type.is_a?(Array) && v.type[0] == :class && v.type[1].is_a?(Module)
        i = kls_id(v.type[1])
        return V.new(opt?(t) ? "Option<i64>.Some(#{i})" : i.to_s, t)
      end
      if v.type == [:arr, :nil] && any?(t) && !kinds_of(t).include?([:arr, :nil]) && (l = kinds_of(t).find { _1.is_a?(Array) && _1[0] == :arr && _1[1] != :nil && _1[1] != :mixed })
        return super(V.new("#{arrays(l[1])}_new([])", l), t, node)
      end
      super
    end
    # def to_h = super.merge(more: ...) in a Data or a Struct: what stands above is the hash of its members, each
    # under its name (no reader of the app's own is asked, as Data#to_h asks none).
    def up(n, args, block, keys = nil)
      name = @fn.def_node&.respond_to?(:name) ? @fn.def_node.name : nil
      if name == :to_h && args.empty? && !block && @fn.kind == :object && @fn.me && inst?(@fn.me.type) && (k = klass(@fn.me.type)) && (k < Data || k < Struct)
        above = k.ancestors.drop_while { !_1.equal?(@fn.mod) }.drop(1)
        owner = above.find { |a| a.instance_methods(false).include?(:to_h) }
        ms = members(k)
        if (owner == Data || owner == Struct) && ms.any? && ms.none? { |m| @app.find_def(k, m) }
          return expr(Prism.parse("{ #{ms.map { "#{_1}: #{_1}" }.join(", ")} }").value.statements.body[0])
        end
      end
      super
    end
    # word.pluralize, word.singularize of a text known when the page runs: the app's own inflections say it, so its
    # own Ruby is asked (runtime/bor_values.rb "inflect"), once for each word. It is made of the word alone.
    def typed_call(me, n, args, used)
      # respond_to?(:call) of what is a lambda or nil (`x.respond_to?(:call) ? x.call : x`): a lambda answers what a
      # Proc answers and nil what nil answers, so where the two differ it is whether there is one.
      if n.name == :respond_to? && opt?(me.type) && (me.type[1] == :proc || (me.type[1].is_a?(Array) && me.type[1][0] == :late)) && args.size.between?(1, 2) && (w = expr(args[0]).lit).is_a?(Symbol) && !n.block
        some, none = Proc.method_defined?(w), NilClass.method_defined?(w)
        return from_ruby(some) if some == none
        there = "#{held(settle(me)).code}.is_some()"
        return V.new(some ? there : "!#{there}", :bool)
      end
      # (the routes' own helpers answer to public_send with a name of their file's themselves: answers.rb)
      return url_helpers_call(me, n, args, used) if me.type == :url_helpers
      # record.object_id: a number that says which record object it is, the same for the same object as long as the
      # request runs. Nothing but another one can be held beside it (`a.object_id != b.object_id`): it is never shown.
      if n.name == :object_id && args.empty? && !n.block
        t = me.type
        return V.new("#{held(me).code}.to_i64()", :oid) if t.is_a?(Array) && t[0] == :obj
        return hold("(match #{held(me).code} { .Some(x) => x.to_i64(), .None => 0 - 1 })", :oid) if opt?(t) && t[1].is_a?(Array) && t[1][0] == :obj
        # (a whole number is one object for each number, and never a record's: numbers below nil's)
        num = ->(x) { "(if #{x} >= 0 { 0 - 2 - 2 * #{x} } else { 2 * #{x} - 1 })" }
        return hold(num[held(me).code], :oid) if t == :int
        return hold("(match #{held(me).code} { .Some(x) => #{num["x"]}, .None => 0 - 1 })", :oid) if t == [:opt, :int]
        return V.new("(0 - 1)", :oid) if t == :nil
      end
      # name.constantize, where the method asks whether the name is one of a list of the source's (LIST.include?(name)):
      # the class of that name when it is one of those; any other name is Rails' to answer for.
      if n.name == :constantize && args.empty? && !n.block && %i[str sym].include?(me.type) && (among = named_classes(n)).any?
        x = held(settle(me))
        out = tmp
        emit "let #{out}: i64 = 0"
        among.each_with_index { |(name, m), i| emit "#{"} else " if i.positive?}if cx.rt.same(#{x.code}, #{text(name)}) { #{out} = #{kls_id(m)}" }
        emit "} else { fail cx.rt.elsewhere(\"constantize of a name the source does not list\") }"
        return V.new(out, :kls)
      end
      # A method asked of a class that is known only when the page runs: asked of each class it may be, in its own arm.
      if kls?(me.type) && (@kls_ids || {}).any? && !%i[== != eql? equal? === name to_s inspect hash is_a? kind_of? instance_of? nil? <= < >= >].include?(n.name)
        x = held(me)
        mods = @kls_ids.keys
        arm = lambda do |i|
          next Thunk.new(-> { emit "if true { fail cx.rt.elsewhere(\"a class met here that was not known of at the build\") }"; V.new("0", :never) }, n.location) if i == mods.size
          Thunk.new(-> { branch(-> { "#{x.code} == #{kls_id(mods[i])}" }, Thunk.new(-> { k = V.new(nil, [:class, mods[i]]); typed_call(k, n, args, used) || nope("`#{n.name}` on #{mods[i]}", n) }, n.location), arm[i + 1], used) }, n.location)
        end
        return expr(arm[0], used:)
      end
      return kls_hash_call(me, n, args, used) || nope("`#{n.name}` on a hash of classes", n) if me.type == :kls_hash
      # range.cover?(x) where x may be one of several kinds or nothing: a number is tested, and anything that is not
      # of the range's kind is not in it (nil, a text, a list), as Ruby says.
      if %i[range bounds].include?(me.type) && %i[cover? include? === member?].include?(n.name) && args.size == 1 && n.block.nil? && me.parts.is_a?(Array)
        code, x = lines { settle(expr(args[0])) }
        if any?(x.type) || opt?(x.type)
          splice(code)
          x = held(x)
          ends = me.parts.compact.map(&:type).reject { _1 == :nil }.uniq
          one = ->(y) { ends.all? { _1 == y.type } ? super(me, n, [given(y, args[0])], used) : from_ruby(false) }
          if opt?(x.type) && !any?(x.type)
            r = tmp
            emit "let #{r} = false"
            some(x) { |y| emit "#{r} = #{truth(settle(one.(y)))}" }
            return V.new(r, :bool)
          end
          return fan(x) { |y| y.type == :nil ? from_ruby(false) : one.(y) }
        end
      end
      if %i[pluralize singularize].include?(n.name) && args.empty? && n.block.nil? && %i[str safe].include?(me.type) && me.lit.nil?
        me = held(settle(me))
        return hold("cx.rt.ask(\"inflect\", [#{text(n.name.to_s)}, #{me.code}])?", :str)
      end
      super
    end
    # Turbo::StreamsChannel.signed_stream_name(parts), asked by the app itself (a name for its own cable channel):
    # the name turbo_stream_from makes of the same parts, signed with the same key (settings.rb).
    def class_call(me, n, args, used)
      k = me.type[1]
      if defined?(Turbo::StreamsChannel) && k.equal?(Turbo::StreamsChannel) && n.name == :signed_stream_name && args.size == 1 && n.block.nil? &&
         k.method(:signed_stream_name).source_location.to_a[0].to_s.match?(%r{/gems/turbo-rails-})
        word = named_stream(settle(stream_word(expr(args[0]), n)), n)
        return hold("cx.rt.signed_word(#{word.code}, #{fact(["stream_key"], "the key Turbo signs with", n).code})?", :str)
      end
      super
    end
    # KINDS = { "tournament" => Tournament, "special" => Special }.freeze: a constant hash whose values are classes.
    # Asked by a key written out it is the class; asked by a key known when the page runs it is one of them or
    # nothing, which is a value of its own here: a number for the class (:kls). Such a value
    # can stand in a pair beside a class written out, and `x.is_a?(it)` asks each class in turn.
    def kls?(t) = t == :kls
    # The classes a name may stand for where it is made a class: the texts of every list of the source's own that the
    # method asks `LIST.include?(name)` of, each with the class it names.
    def named_classes(n)
      d = @fn.def_node or return {}
      who = n.receiver&.slice or return {}
      found = {}
      look = lambda do |x|
        if x.is_a?(Prism::CallNode) && x.name == :include? && x.arguments&.arguments&.size == 1 && x.arguments.arguments[0].slice == who && (x.receiver.is_a?(Prism::ConstantReadNode) || x.receiver.is_a?(Prism::ConstantPathNode))
          list = (lines { expr(x.receiver) }[1] rescue nil)
          names = list && (list.lit.is_a?(Array) ? list.lit : list.parts && list.parts[0] == :list ? list.parts[1].map(&:lit) : nil)
          (names || []).each { |s| m = s.is_a?(String) ? (s.constantize rescue nil) : nil; found[s] = m if m.is_a?(Class) }
        end
        x.compact_child_nodes.each(&look)
      end
      look[d]
      found
    end
    # Each class that is ever such a value has a number, the same wherever it is met.
    def kls_id(m) = (@kls_ids ||= {})[m] ||= @kls_ids.size
    def blood(t) = kls?(t) || t == :oid ? "i64" : super
    def equal(a, b, no)
      return super unless a.type == :oid || b.type == :oid
      nope("an object_id beside #{show(a.type == :oid ? b.type : a.type)}") unless a.type == b.type
      V.new("(#{a.code} #{no ? "!=" : "=="} #{b.code})", :bool)
    end
    def to_text(v, *more) = v.is_a?(V) && v.type == :oid ? nope("an object_id that is shown") : super
    def zero(t) = kls?(t) ? "0" : super
    def show(t) = kls?(t) ? "a class known when the page runs" : t == :kls_hash ? "a hash of classes" : t == :oid ? "an object_id" : super
    def unitable?(t) = kls?(t) || super
    def static?(v) = v.type == :kls_hash || super
    def join(a, b, at = nil)
      return super if a == b
      x, y = [a, b].map { |t| t.is_a?(Array) && t[0] == :opt ? t[1] : t }
      o = x == :kls ? y : y == :kls ? x : nil
      fits = o && (o == :nil || o == :kls || (o.is_a?(Array) && o[0] == :class && o[1].is_a?(Module)))
      return super unless fits
      a == :nil || b == :nil || opt?(a) || opt?(b) ? [:opt, :kls] : :kls
    end
    # [ Tournament, slug ]: a class written out in a list that is used as a value is such a value, by its number.
    def settle(v)
      if v.parts && v.parts[0] == :list && v.parts[1].any? { |x| x.type.is_a?(Array) && x.type[0] == :class && x.type[1].is_a?(Module) && !x.parts } && @kls_ids
        return super(list_of(v.parts[1].map { |x| x.type.is_a?(Array) && x.type[0] == :class && x.type[1].is_a?(Module) && !x.parts ? V.new(kls_id(x.type[1]).to_s, :kls) : x }))
      end
      super
    end
    def kls_hash_call(me, n, args, _used)
      h = me.lit
      mods = h.values.uniq
      case n.name
      when :[], :fetch
        return nil unless args.size == 1 && n.block.nil?
        k = settle(expr(args[0]))
        if k.lit.is_a?(String) || k.lit.is_a?(Symbol)
          m = h[k.lit] || h[k.lit.to_s]
          return m ? V.new(nil, [:class, m]) : (n.name == :[] ? Ruby::NIL : nope("#{k.lit}, which the hash has not", n))
        end
        return nil unless n.name == :[] && %i[str sym].include?(bare(k.type)) && h.keys.all?(String)
        k = held(k)
        x = opt?(k.type) ? "x" : k.code
        out = tmp
        emit "let #{out}: Option<i64> = .None"
        emit "if #{k.code} is .Some(x) {" if opt?(k.type)
        h.each_with_index { |(name, m), i| emit "#{"} else " if i.positive?}if cx.rt.same(#{x}, #{text(name)}) { #{out} = .Some(#{kls_id(m)})" }
        emit "}"
        emit "}" if opt?(k.type)
        V.new(out, [:opt, :kls])
      when :key
        return nil unless args.size == 1 && n.block.nil?
        # key(thing.class): the class is known by the thing's kind; of nothing it is NilClass.
        if (c = args[0]).is_a?(Prism::CallNode) && c.name == :class && c.receiver && c.arguments.nil? && c.block.nil?
          r = settle(expr(c.receiver))
          one = ->(y) { t = y.type; m = t == :nil ? NilClass : (t.is_a?(Array) && %i[inst obj].include?(t[0]) ? klass(t) : nope("the class of #{show(t)} as a key", n)); from_ruby(h.key(m)) }
          return fan(r) { |y| one.(y) } if any?(r.type)
          if opt?(r.type)
            r = held(r)
            some, none = one.(V.new("x", r.type[1])), one.(Ruby::NIL)
            out = tmp
            emit "let #{out}: Option<rt.S> = #{none.type == :nil ? ".None" : ".Some(#{none.code})"}"
            emit "if #{r.code}.is_some() { #{out} = #{some.type == :nil ? ".None" : ".Some(#{some.code})"} }"
            return V.new(out, [:opt, :str])
          end
          return one.(r)
        end
        k = settle(expr(args[0]))
        return from_ruby(h.key(k.type[1])) if k.type.is_a?(Array) && k.type[0] == :class
        return nil unless kls?(bare(k.type))
        k = held(k)
        out = tmp
        emit "let #{out}: Option<rt.S> = .None"
        x = opt?(k.type) ? "x" : k.code
        emit "if #{k.code} is .Some(x) {" if opt?(k.type)
        mods.each { |m| emit "if #{x} == #{kls_id(m)} { #{out} = .Some(#{text(h.key(m).to_s)}) }" }
        emit "}" if opt?(k.type)
        V.new(out, [:opt, :str])
      when :keys then args.empty? ? from_ruby(h.keys) : nil
      when :key?, :has_key?, :include?, :member?
        return nil unless args.size == 1
        k = settle(expr(args[0]))
        return from_ruby(h.key?(k.lit) || h.key?(k.lit.to_s)) if k.lit.is_a?(String) || k.lit.is_a?(Symbol)
        return nil unless k.type == :str
        V.new("(#{h.keys.map { "cx.rt.same(#{held(k).code}, #{text(_1)})" }.join(" || ")})", :bool)
      when :size, :length, :count then args.empty? && n.block.nil? ? from_ruby(h.size) : nil
      end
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
