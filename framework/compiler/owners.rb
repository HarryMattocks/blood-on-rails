# frozen_string_literal: true
# belongs_to ..., polymorphic: true, read: `note.about` is the record its kind and key name.
#
# What it may be is known where the app is built: the models that say `has_many ..., as: :about` (or `has_one`); where
# none says so, any model of the app. The value is one of those, with a mark that says which, and what is asked of it
# is compiled once for each. A row whose kind names anything else is Rails' to read, as is a model with kinds of its
# own, a key of its own or a default scope.
#
# As in Rails, a record is looked up once: what was found is kept for the record that asked, for as long as its kind
# and key stay what they were, and what `about=` was given is the record handed back. Under `includes(:about)` the
# records of each kind come in one query, and rows that name the same record share it.
module Bor
  module Owners
    def owner_models = ActiveRecord::Base.descendants.select { |m| m.name && !m.abstract_class? }.sort_by(&:name)
    # The models a polymorphic association of `c` may name.
    def owner_kinds(c, r)
      mine = @app.model(c)
      all = owner_models
      said = all.select do |m|
        m.reflect_on_all_associations.any? { |x| %i[has_many has_one].include?(x.macro) && x.options[:as] == r.name && (x.klass == mine rescue false) }
      end
      # `validates :item_type, inclusion: { in: %w[Post Page] }` says so as well.
      named = mine.validators_on(r.foreign_type.to_sym).filter_map { |v| v.options[:in] if v.is_a?(ActiveModel::Validations::InclusionValidator) && v.options[:in].is_a?(Array) }.flatten
      said |= all.select { |m| named.include?(m.polymorphic_name) }
      said.empty? ? all : said
    end
    def owner_plain?(m)
      m.descendants.empty? && m.base_class == m && signed_by_id?(m) && m.default_scopes.empty? && @app.tables.key?(m.table_name) && @app.columns(m.name).find { _1.name == "id" }&.type == :int
    rescue Blocked, Refused
      raise
    rescue Unsupported
      false
    end
    # What reading the association takes: its columns, the kinds that are found here with the code that finds each,
    # the type of what comes back, and where what was found is kept.
    def owners_of(c, r, n)
      key, kind = r.foreign_key.to_s, r.foreign_type.to_s
      held_cols = cols(c).any? { _1.name == key && _1.type == :int } && cols(c).any? { _1.name == kind && _1.type == :str }
      nope("the association #{r.name}, whose key or kind is not held as a number and a text", n) unless held_cols
      nope("the association #{r.name}, which has a rule or a key of its own", n) if r.scope || r.options[:primary_key]
      ms = owner_kinds(c, r)
      nope("the association #{r.name}, which may be any of #{ms.size} models", n) if ms.size > 64
      id = tmp
      found = ms.select { owner_plain?(_1) }.filter_map do |m|
        code, v = lines { found_with(m, "x.find_by(id: bor_owner)", { bor_owner: V.new(id, :int) }, n) }
        [m, code, v]
      rescue Blocked, Refused
        raise
      rescue Unsupported => e
        STDERR.puts "#{c}##{r.name} not of a #{m}: #{e.message} #{e.at}" if ENV["BOR_WHY"]
        nil
      end
      t = found.map { _3.type }.reject { _1 == :never }.reduce { |a, b| join(a, b) }
      nope("the association #{r.name}, none of whose kinds is found here", n) if t.nil?
      t = opt(t)
      # Named as the pools that are cut back after every request are (objects.rb).
      pool = "t_own_#{flat(c)}_#{r.name}"
      @pools[pool] = "(u32, rt.S, i64, #{blood(t)})"
      shape = { t:, pool: "cx.#{pool}", words: found.map { |m, _, _| [m.polymorphic_name, m.name] }, key:, kind: }
      # The rows of a relation are read by a function of the model's own: it learns what to keep, and is written again.
      if (@owner_shapes ||= {})[[c, r.name]] != shape
        @owner_shapes[[c, r.name]] = shape
        @changed = true
      end
      shape.merge(id:, found:)
    end

    def owner_of_many(me, r, n)
      c = me.type[1]
      o = owners_of(c, r, n)
      me = held(me)
      a, t, pool, id = rec(me), o[:t], o[:pool], o[:id]
      out, hit, kd, i = tmp, tmp, tmp, tmp
      emit "let #{out}: #{blood(t)} = #{zero(t)}"
      emit "if #{a}.c_#{o[:key]} is .Some(#{id}) { if #{a}.c_#{o[:kind]} is .Some(#{kd}) { if !cx.rt.blank(#{kd}) {"
      emit "let #{hit} = false"
      emit "let #{i} = #{pool}.len()"
      emit "while #{i} > 0 { #{i} -= 1"
      emit "if #{pool}[#{i}].0 == #{me.code} && #{pool}[#{i}].2 == #{id} && cx.rt.same(#{pool}[#{i}].1, #{kd}) { #{out} = #{pool}[#{i}].3\n#{hit} = true\nbreak } }"
      emit "if !#{hit} {"
      o[:found].each_with_index do |(m, code, v), at|
        emit "#{"else " if at.positive?}if cx.rt.same(#{kd}, #{text(m.polymorphic_name)}) {"
        @fn.lines.concat(code)
        emit "#{out} = #{coerce(v, t, n).code}" unless v.type == :never
        emit "}"
      end
      emit "else { fail cx.rt.elsewhere(#{q("#{r.name} of a kind that is not found here")}) }"
      emit "#{pool}.push((#{me.code}, #{kd}, #{id}, #{out}))"
      emit "}"
      emit "} } }"
      V.new(out, t)
    end

    # record.about = other: the record given is the one `about` hands back.
    def assoc_set(me, r, v, node)
      return super unless r.macro == :belongs_to && r.polymorphic?
      me = held(me)
      v = settle(v)
      v = held(v) unless v.type == :nil
      res = super(me, r, v, node)
      t = bare(v.type)
      return res unless t.is_a?(Array) && t[0] == :obj
      o = begin
        owners_of(me.type[1], r, node)
      rescue Blocked, Refused
        raise
      rescue Unsupported
        nil
      end
      return res unless o && kinds_of(o[:t]).include?(t)
      keep = ->(x) { emit "if #{rec(x)}.c_id is .Some(i) { #{o[:pool]}.push((#{me.code}, #{text(@app.model(t[1]).polymorphic_name)}, i, #{coerce(x, o[:t], node).code})) }" }
      if opt?(v.type)
        x = tmp
        code, = lines { keep.(V.new(x, t)) }
        emit "if #{v.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "}"
      else keep.(v) end
      res
    end

    # ---------- the class of a value that is one of several ----------

    # `about.class` is a class the program only knows when it runs: its name, and whether it is a given class.
    def class_of?(t) = t.is_a?(Array) && t[0] == :class_of
    def show(t) = class_of?(t) ? "the class of #{show(t[1])}" : super
    def blood(t) = class_of?(t) ? blood(t[1]) : super
    def zero(t) = class_of?(t) ? zero(t[1]) : super
    def class_now(x, n)
      return NilClass if x.type == :nil
      ks = ruby_kind(x.type)
      ks && ks.size == 1 ? ks[0] : nope("the class of #{show(x.type)}", n)
    end
    def typed_call(me, n, args, used)
      if n.name == :equal? && args.size == 1 && n.block.nil? && !class_of?(me.type)
        a = settle(me)
        return super unless any?(a.type) || any?(settle(expr(args[0])).type)
        return same_place(a, settle(expr(args[0])), n)
      end
      return super unless any?(me.type) && n.name == :class && args.empty? && n.block.nil?
      me = held(settle(me))
      V.new(me.code, [:class_of, me.type])
    end
    # a.equal?(b) where one of them may be of several kinds: the very same thing only when both are of one kind.
    def same_place(a, b, n)
      u = union(a.type, b.type) or nope("equal? of #{show(a.type)} and #{show(b.type)}", n)
      a, b = held(coerce(a, u)), held(coerce(b, u))
      fan(a) do |x|
        fan(b) do |y|
          next V.new((x.type == :nil && y.type == :nil).to_s, :bool) if x.type != y.type || x.type == :nil
          nope("equal? of #{show(x.type)}", n) unless x.type.is_a?(Array) && %i[obj inst arr hash].include?(x.type[0])
          V.new("(#{x.code} == #{y.code})", :bool)
        end
      end
    end
    def class_of_call(me, n, args, _used)
      return nil unless args.empty? && n.block.nil?
      v = V.new(me.code, me.type[1])
      case n.name
      when :name, :to_s then fan(v) { |x| x.type == :bool ? hold("(if #{x.code} { #{text("TrueClass")} } else { #{text("FalseClass")} })", :str) : V.new(text(class_now(x, n).name), :str) }
      when :itself then me
      end
    end
    def equal(a, b, no)
      a, b = b, a if class_of?(b.type) && !class_of?(a.type)
      return super unless class_of?(a.type)
      nope("the class of #{show(a.type[1])} compared with #{show(b.type)}", nil) unless b.type.is_a?(Array) && b.type[0] == :class && b.type[1].is_a?(Module)
      r = fan(V.new(a.code, a.type[1])) { |x| V.new((class_now(x, nil) == b.type[1]).to_s, :bool) }
      V.new(no ? "!#{r.code}" : r.code, :bool)
    end
    def to_text(v, *more) = class_of?(v.type) ? class_of_call(v, Prism.parse("x.name").value.statements.body[0], [], true) : super

    # includes(:about)
    def wanted(c, v, n, &found)
      super
      list = v.type == :options ? v.lit.map { |k, _| k } : v.type.is_a?(Array) && v.type[0] == :arr ? v.parts[1].flat_map { _1.type == :options ? _1.lit.keys : _1.lit } : [v.lit]
      list.each do |s|
        r = @app.reflection(c, s.to_s)
        next unless r && r.macro == :belongs_to && r.polymorphic?
        learn([:preload, c, s.to_sym], :bool)
        found.(s.to_s)
      end
    end
    def preloads(c, list)
      super + @app.model(c).reflect_on_all_associations(:belongs_to).select(&:polymorphic?).flat_map do |r|
        next [] unless @types[[:preload, c, r.name]]
        key, kind = "c_#{r.foreign_key}", "c_#{r.foreign_type}"
        next [] unless cols(c).any? { _1.name == r.foreign_key.to_s && _1.type == :int } && cols(c).any? { _1.name == r.foreign_type.to_s && _1.type == :str }
        o = (@owner_shapes || {})[[c, r.name]]
        row = "#{pool(c)}[x.to_u64()]"
        each = "for i in 0..#{list}[a.to_u64()].len() { let x = #{list}[a.to_u64()][i]"
        words = o ? o[:words] : []
        known = words.map { |w, _| "cx.rt.same(kd, #{text(w)})" }
        # Rails loads every kind the rows name: one this code does not find is Rails' to load, whoever reads it.
        out = ["if cx.rt.preloads(q, #{text(r.name.to_s)}) {", each,
               "if #{row}.#{key} is .Some(_) { if #{row}.#{kind} is .Some(kd) { if !cx.rt.blank(kd)#{" && !(#{known.join(" || ")})" if known.any?} { fail cx.rt.elsewhere(#{q("#{r.name} of a kind that is not found here")}) } } } }"]
        words.each do |word, to|
          got = coerce(V.new("k.to_u32()", [:obj, to]), o[:t]).code
          out.concat(["if true {", "let ids: Vec<i64> = []", each,
                      "if #{row}.#{kind} is .Some(kd) { if cx.rt.same(kd, #{text(word)}) { if #{row}.#{key} is .Some(id) { if !ids.contains(id) { ids.push(id) } } } } }",
                      "let from = #{pool(to)}.len()",
                      "if ids.len() > 0 {", "let at = cx.rt.begin()", "cx.rt.add(#{text("#{select(to)} WHERE \"id\" IN (")})", "for i in 0..ids.len() { if i > 0 { cx.rt.text.push_str(\", \") }", "cx.rt.text.push_i64(ids[i]) }", "cx.rt.text.push_str(\")\")",
                      "let sql = cx.rt.done(at)", "let st = cx.rt.sql_once(sql)?", "while cx.rt.step(st)? { let _ = #{model_fn(to, :load)}(mut cx, st)? }", "rt.Sqlite.finish(st)", "}",
                      each, "if #{row}.#{kind} is .Some(kd) { if cx.rt.same(kd, #{text(word)}) { if #{row}.#{key} is .Some(id) {",
                      "let got: #{blood(o[:t])} = #{zero(o[:t])}",
                      "for k in from..#{pool(to)}.len() { if #{pool(to)}[k].c_id == #{row}.#{key} { got = #{got} } }",
                      "#{o[:pool]}.push((x, kd, id, got))", "} } } }", "}"])
        end
        out << "}"
      end
    end
  end
  class Compiler
    prepend Owners
  end
end
