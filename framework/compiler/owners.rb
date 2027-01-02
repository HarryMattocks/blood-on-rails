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
      # The class of one value with the class of another (`[content.class, content.id]` as a key): each kind of the
      # one with each kind of the other, which the compiler knows to be one class or two.
      if class_of?(b.type)
        r = fan(V.new(a.code, a.type[1])) { |x| fan(V.new(b.code, b.type[1])) { |y| V.new((class_now(x, nil) == class_now(y, nil)).to_s, :bool) } }
        return V.new(no ? "!#{r.code}" : r.code, :bool)
      end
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
      follow_included(c, v, [], &found) unless n.name == :eager_load
      unsure_now
    end

    # ---------- an association through another, loaded beforehand ----------

    # video.players (has_many :players, through: :appearances), read one record at a time, is one query with an INNER
    # JOIN. Named in `includes` or `preload` it is what Rails' preloader makes of it: the join rows of all the records
    # in one query, the records they name in a second, and for each record its own in the order of its join rows, one
    # for every join row (twice if two rows name it). The database gives the two in different orders, so what was
    # loaded beforehand is loaded here in the same two queries and kept with the record (targets.rb keeps it). So for
    # one that has many through each of its many (user.received, the comments on the user's articles): each join
    # row's own, in the order the second query gives them.
    #
    # Loaded beforehand in a way that is not followed here (deeper down, under what is itself many, with a rule and no
    # order, by names chosen while the program runs), the request is marked, and who then reads such an association
    # in it asks Rails.
    def plain_through?(c, r)
      return false unless r.macro == :has_many && r.through_reflection? && r.scope.nil?
      t, s = r.through_reflection, r.source_reflection
      return false if t.scope || s.scope || s.polymorphic? || t.through_reflection? || s.through_reflection? || t.type || s.type
      return false unless t.macro == :has_many && %i[belongs_to has_many].include?(s.macro) && @app.tables.key?(t.klass.table_name) && @app.tables.key?(r.klass.table_name)
      whole = ->(k, name) { @app.columns(k).any? { _1.name == name.to_s && _1.type == :int } }
      link, at = through_link(s)
      whole.(c, key_of_own(t)) && whole.(t.klass.name, t.foreign_key) && whole.(t.klass.name, link) && whole.(r.klass.name, at)
    end
    # The column of a join row that says which records are its own, and the column of those records it is found in.
    def through_link(s) = s.macro == :belongs_to ? [s.foreign_key.to_s, key_of_other(s)] : [key_of_own(s), s.foreign_key.to_s]
    # What a value given to `includes` names: [name, what is named under it]; nil when that is not known here.
    def included_names(v)
      return [] if v.nil? || v.type == :nil
      return v.lit.map { |k, x| [k.to_sym, x] } if v.type == :options && v.lit.is_a?(Hash)
      return [[v.lit.to_sym, nil]] if v.lit.is_a?(Symbol) || v.lit.is_a?(String)
      things = v.parts && v.parts[0] == :list ? v.parts[1] : v.lit.is_a?(Array) ? v.lit : nil
      things&.flat_map do |x|
        x = from_ruby(x) unless x.is_a?(V)
        (x && included_names(x)) or return nil
      end
    end
    def follow_included(c, v, path, deep: true, &found)
      names = included_names(v) or return unsure_all(c)
      names.each do |name, under|
        r = @app.reflection(c, name.to_s) or next
        if r.through_reflection? && %i[has_many has_one].include?(r.macro)
          above = path[0]
          plain = plain_through?(c, r) && (above.nil? || (deep && path.size == 1 && nestable?(above[1])))
          if plain
            through_kept(c, r)
            if above
              learn([:preload_in, above[0], above[1].name, name], :bool)
              found.("#{above[1].name}.#{name}")
            else
              learn([:preload, c, name], :bool)
              found.(name.to_s)
            end
          elsif out_of_order?(r)
            unsure(c, r)
          end
        end
        follow_included(r.klass.name, under, path + [[c, r]], deep:, &found) if under && !r.polymorphic?
      end
    end
    def nestable?(r) = r.macro == :belongs_to && !r.polymorphic? && r.scope.nil? && @app.tables.key?(r.klass.table_name)
    # Whether what the preloader gives may stand in another order than what the one query with the JOIN gives: a
    # has_many with no order of its own; a has_one that goes through many.
    def out_of_order?(r)
      return [r.through_reflection, r.source_reflection].any? { _1.macro == :has_many } if r.macro == :has_one
      sc = r.scope or return true
      return true unless sc.arity.zero?
      r.klass.unscoped.instance_exec(&sc).order_values.empty?
    rescue StandardError
      true
    end
    def through_kept(c, r)
      return if given_many?(c, r)
      ((@given_many ||= {})[c.to_s] ||= []) << r.name.to_s
      once_more
    end
    def unsure(c, r)
      @unsure_here = true
      return if (@unsure ||= {})[[c.to_s, r.name]]
      @unsure[[c.to_s, r.name]] = true
      once_more
    end
    # Names chosen while the program runs: any association of the model that goes through another may be among them,
    # and of what it belongs to.
    def unsure_all(c)
      ([c] + @app.model(c).reflect_on_all_associations(:belongs_to).reject(&:polymorphic?).map { _1.klass.name }).uniq.each do |k|
        @app.model(k).reflect_on_all_associations.each { |r| unsure(k, r) if r.through_reflection? && %i[has_many has_one].include?(r.macro) && out_of_order?(r) }
      end
      nil
    end
    def unsure_now
      emit "cx.rt.unsure = true" if @unsure_here
      @unsure_here = nil
    end
    def association(me, r, n)
      if @unsure && @unsure[[me.type[1].to_s, r.name]]
        c = me.type[1].to_s
        if plain_through?(c, r)
          # Whether this record's were loaded beforehand is not known: with the two queries of a preloader and with the
          # one with the JOIN, they stand in the same order or the request is Rails'.
          through_kept(c, r)
          me = held(me)
          emit "if cx.rt.unsure { #{model_fn(c, :either_order, r.name.to_s)}(mut cx, #{me.code})? }"
        else
          emit "if cx.rt.unsure { fail cx.rt.elsewhere(#{q("the association #{r.name}, loaded beforehand in a way that is not followed here")}) }"
        end
      end
      super
    end
    # The two queries, for the records of a list that do not hold theirs yet.
    def write_through(c, name, assoc)
      r = @app.reflection(c, assoc)
      t, s = r.through_reflection, r.source_reflection
      mid, to = t.klass.name, r.klass.name
      list, got = arrays([:obj, c]), arrays([:obj, to])
      all = @app.columns(mid).map(&:name)
      own = "#{pool(c)}[x.to_u64()]"
      each = "for i in 0..#{list}[a.to_u64()].len() { let x = #{list}[a.to_u64()][i]"
      holds = ["let has = false", "if #{own}.h_#{assoc} is .Some(h) { if cx.rt.rels[h.to_u64()].rows is .Some(_) { has = true } }"]
      ask = lambda do |sql, ids|
        ["let st = cx.rt.ids_in(#{text(sql)}, #{ids})?"]
      end
      link, at = through_link(s)
      on = "#{cq(mid, link)} = #{cq(to, at)}"
      [sig(name, ", a: u32", "bool"), "let ids: Vec<i64> = []", each, *holds,
       "if !has { if #{own}.c_#{key_of_own(t)} is .Some(id) { if !ids.contains(id) { ids.push(id) } } } }",
       "let whose: Vec<i64> = []", "let which: Vec<i64> = []", "let wanted: Vec<i64> = []",
       "if ids.len() > 0 {", *ask.("SELECT #{all.map { cq(mid, _1) }.join(", ")} FROM #{tq(mid)} WHERE #{cq(mid, t.foreign_key)} IN (", "ids"),
       "while cx.rt.step(st)? { if cx.rt.col_int(st, #{all.index(t.foreign_key.to_s)}) is .Some(w) { if cx.rt.col_int(st, #{all.index(link)}) is .Some(k) {",
       "whose.push(w)", "which.push(k)", "if !wanted.contains(k) { wanted.push(k) } } } }", "cx.rt.ids_done(st)", "}",
       "let from = #{pool(to)}.len()",
       "if wanted.len() > 0 {", *ask.("#{select(to)} WHERE #{cq(to, at)} IN (", "wanted"),
       "while cx.rt.step(st)? { let _ = #{model_fn(to, :load)}(mut cx, st)? }", "cx.rt.ids_done(st)", "}",
       "let till = #{pool(to)}.len()",
       each, *holds, "if !has {", "let l = #{got}_new([])",
       "if #{own}.c_#{key_of_own(t)} is .Some(id) {",
       "for m in 0..whose.len() { if whose[m] == id { for k in from..till { if #{pool(to)}[k].c_#{at} is .Some(j) { if j == which[m] { #{got}[l.to_u64()].push(k.to_u32()) } } } } }",
       "}",
       "let q = cx.rt.rel_where(cx.rt.rel_joins(cx.rt.rel(), #{text(" INNER JOIN #{tq(mid)} ON #{on}")}), #{text("#{cq(mid, t.foreign_key)} = ?")}, [rt.int_bind(#{own}.c_#{key_of_own(t)})])",
       "#{own}.h_#{assoc} = .Some(cx.rt.rel_holding(q, l))",
       "} }", "true", "}"]
    end
    # One record's, where it is not known whether they were loaded beforehand: read both ways, which must agree.
    def write_either_order(c, name, assoc)
      r = @app.reflection(c, assoc)
      t, mid, to = r.through_reflection, r.through_reflection.klass.name, r.klass.name
      link, at = through_link(r.source_reflection)
      own, got = "#{pool(c)}[me.to_u64()]", arrays([:obj, to])
      [sig(name, ", me: u32", "bool"),
       "if #{own}.h_#{assoc} is .Some(h) { if cx.rt.rels[h.to_u64()].rows is .Some(_) { return true } }",
       "let one = #{arrays([:obj, c])}_new([me])", "let _ = #{model_fn(c, :through, assoc)}(mut cx, one)?",
       "let .Some(h) = #{own}.h_#{assoc} else { return true }", "let .Some(a) = cx.rt.rels[h.to_u64()].rows else { return true }",
       "let q = cx.rt.rel_where(cx.rt.rel_joins(cx.rt.rel(), #{text(" INNER JOIN #{tq(mid)} ON #{cq(mid, link)} = #{cq(to, at)}")}), #{text("#{cq(mid, t.foreign_key)} = ?")}, [rt.int_bind(#{own}.c_#{key_of_own(t)})])",
       "let b = #{model_fn(to, :rows)}(mut cx, q)?",
       "let same = #{got}[a.to_u64()].len() == #{got}[b.to_u64()].len()",
       "if same { for i in 0..#{got}[a.to_u64()].len() { if #{pool(to)}[#{got}[a.to_u64()][i].to_u64()].c_id != #{pool(to)}[#{got}[b.to_u64()][i].to_u64()].c_id { same = false } } }",
       "if !same { fail cx.rt.elsewhere(#{q("the association #{assoc}, whose order hangs on whether it was loaded beforehand")}) }", "true", "}"]
    end
    # Where Rails answers from the records a query holds and this code would ask the database, the order may differ.
    GIVEN_READS = %i[pluck pick ids take second third fourth fifth forty_two second_to_last third_to_last].freeze
    def rel_call(me, n, args, used)
      return super unless @given_many && me.code && (GIVEN_READS.include?(n.name) || (%i[first last].include?(n.name) && args.any?))
      me = held(me)
      emit "if cx.rt.given(#{me.code}) { fail cx.rt.elsewhere(#{q("#{n.name} of an association that holds its records")}) }"
      super
    end
    # ActiveRecord::Associations::Preloader.new(records:, associations:).call loads the same for records already read.
    def class_call(me, n, args, used)
      k = me.type[1]
      return super unless defined?(ActiveRecord::Associations::Preloader) && k == ActiveRecord::Associations::Preloader && n.name == :new
      o = args.size == 1 && !n.block ? expr(args[0]) : nil
      nope("a preloader made with #{args.map(&:slice).join(", ")}", n) unless o && o.type == :options && o.lit.is_a?(Hash) && o.lit.keys.sort == %i[associations records]
      V.new(nil, :preloader, Loads.new(held(settle(o.lit[:records])), o.lit[:associations]))
    end
    def preloader_call(me, n, args, used)
      return super unless me.lit.is_a?(Loads) && n.name == :call && args.empty?
      recs, spec = me.lit.records, me.lit.names
      t = opt?(recs.type) ? recs.type[1] : recs.type
      # A list that may hold nil: Ruby's preloader fails on one, so with one in it the request is Rails'.
      if arr?(recs.type) && opt?(recs.type[1]) && recs.type[1][1].is_a?(Array) && recs.type[1][1][0] == :obj
        out, i, x = hold("#{arrays(recs.type[1][1])}_new([])", [:arr, recs.type[1][1]]), tmp, tmp
        emit "for #{i} in 0..#{slot(arrays(recs.type[1]), recs)}.len() {"
        emit "let .Some(#{x}) = #{slot(arrays(recs.type[1]), recs)}[#{i}] else { fail cx.rt.elsewhere(\"a preloader given nil\") }"
        emit "#{slot(arrays(recs.type[1][1]), out)}.push(#{x})"
        emit "}"
        recs, t = out, out.type
      end
      # Records of several models: each model's are loaded, as Rails does; a thing that is no record is its error.
      if arr?(recs.type) && any?(recs.type[1])
        ms = kinds_of(recs.type[1]).select { |k| k.is_a?(Array) && k[0] == :obj }
        nope("a preloader for #{show(recs.type)}", n) if ms.empty?
        recs = held(recs)
        ms.each do |m|
          own, i = hold("#{arrays(m)}_new([])", [:arr, m]), tmp
          emit "for #{i} in 0..#{len(recs)} {"
          x = V.new(at(recs, i), recs.type[1])
          no_record = "fail cx.rt.elsewhere(\"a preloader given what is no record\")"
          emit "if #{x.code} is .K#{kind_id(m)}(one) { #{slot(arrays(m), own)}.push(one) } else { #{"if !(#{ms.map { |o| "#{x.code} is .K#{kind_id(o)}(_)" }.join(" || ")}) { #{no_record} }" if m == ms[0]} }"
          emit "}"
          preloader_call(V.new(nil, me.type, Loads.new(own, spec)), n, args, used)
        end
        return V.new(".None", :nil)
      end
      c = t.is_a?(Array) && (t[0] == :rel ? t[1] : arr?(t) && t[1].is_a?(Array) && t[1][0] == :obj ? t[1][1] : nil)
      nope("a preloader for #{show(recs.type)}", n) unless c.is_a?(String)
      follow_included(c, spec, [], deep: false) do |name|
        load = lambda do |x|
          list = t[0] == :rel ? hold("#{model_fn(c, :rows)}(mut cx, #{x.code})?", [:arr, [:obj, c]]) : x
          emit "let _ = #{model_fn(c, :through, name)}(mut cx, #{list.code})?"
        end
        # no records at all: nothing to load
        opt?(recs.type) ? some(recs) { |x| load.(x) } : load.(recs)
      end
      unsure_now
      V.new(".None", :nil)
    end
    Loads = Struct.new(:records, :names)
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
                      "if ids.len() > 0 {", "let st = cx.rt.ids_in(#{text("#{select(to)} WHERE \"id\" IN (")}, ids)?", "while cx.rt.step(st)? { let _ = #{model_fn(to, :load)}(mut cx, st)? }", "cx.rt.ids_done(st)", "}",
                      each, "if #{row}.#{kind} is .Some(kd) { if cx.rt.same(kd, #{text(word)}) { if #{row}.#{key} is .Some(id) {",
                      "let got: #{blood(o[:t])} = #{zero(o[:t])}",
                      "for k in from..#{pool(to)}.len() { if #{pool(to)}[k].c_id == #{row}.#{key} { got = #{got} } }",
                      "#{o[:pool]}.push((x, kd, id, got))", "} } } }", "}"])
        end
        out << "}"
      end + through_preloads(c, list)
    end
    def through_preloads(c, list)
      own = (@given_many&.dig(c.to_s) || []).select { @types[[:preload, c, _1.to_sym]] }.map do |nm|
        "if cx.rt.preloads(q, #{text(nm)}) { let _ = #{model_fn(c, :through, nm)}(mut cx, a)? }"
      end
      own + belongs(c).flat_map do |above|
        next [] unless nestable?(above)
        d = above.klass.name
        (@given_many&.dig(d) || []).select { @types[[:preload_in, c, above.name, _1.to_sym]] }.flat_map do |nm|
          l = arrays([:obj, d])
          ["if cx.rt.preloads(q, #{text("#{above.name}.#{nm}")}) {", "let l = #{l}_new([])",
           "for i in 0..#{list}[a.to_u64()].len() { let x = #{list}[a.to_u64()][i]",
           "if #{pool(c)}[x.to_u64()].a_#{above.name} is .Some(k) { if !#{l}[l.to_u64()].contains(k) { #{l}[l.to_u64()].push(k) } } }",
           "let _ = #{model_fn(d, :through, nm)}(mut cx, l)?", "}"]
        end
      end
    end
  end
  class Compiler
    prepend Owners
  end
end
