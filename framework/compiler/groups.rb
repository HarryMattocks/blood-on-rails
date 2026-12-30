module Bor
  # group(:status).count and its kin: a hash from what the rows are grouped by to their count, sum, least or most.
  # Stands in front of relations.rb.
  module Groups
    def blood(t) = t.is_a?(Array) && t[0] == :grouped ? "u32" : super
    def rel_call(me, n, args, used)
      return super unless n.name == :group
      c = me.type[1]
      names = args.map { |a| x = expr(a); x.lit.is_a?(Symbol) || (x.lit.is_a?(String) && x.type != :sql && x.lit.match?(/\A\w+\z/)) ? x.lit.to_s : nope("group by #{a.slice[0, 40]}", n) }
      nope("group by nothing, or by more than two columns", n) unless (1..2).cover?(names.size)
      names.each { |nm| cols(c).any? { _1.name == nm && !_1.type.is_a?(Array) && _1.type != :json } or nope("group by #{nm}, which is no plain column of #{c}", n) }
      V.new(me.code, [:grouped, c, names])
    end
    def grouped_call(me, n, args, _used)
      _, c, names = me.type
      return nil if n.block
      what, value =
        case n.name
        when :count, :size
          a = args[0] && expr(args[0]).lit
          return nil unless args.size <= 1 && (a.nil? || a == :all)
          ["COUNT(*)", :int]
        when :sum, :maximum, :minimum
          k = args.size == 1 && cols(c).find { _1.name == expr(args[0]).lit.to_s } or return nil
          nope("#{n.name} of #{k.name}, a #{show(k.type)}, by group", n) unless n.name == :sum ? k.type == :int && !@app.enum(c, k.name) : %i[int time date].include?(k.type) && !@app.enum(c, k.name)
          ["#{{ sum: "SUM", maximum: "MAX", minimum: "MIN" }[n.name]}(#{cq(c, k.name)})", k.type]
        else return nil end
      ks = names.map { |nm| cols(c).find { _1.name == nm } }
      key_types = ks.map { |k| @app.enum(c, k.name) ? :str : k.type }
      kt = key_types.size == 1 ? key_types[0] : [:tup, key_types]
      h = hash_new(kt, value)
      st = tmp
      emit "let #{st}: u64 = rt.w_group_open(mut cx.rt, #{me.code}, #{text("SELECT #{ks.map { cq(c, _1.name) }.join(", ")}, #{what} FROM #{tq(c)}")}, #{text(" GROUP BY #{ks.map { cq(c, _1.name) }.join(", ")}")})?"
      emit "while cx.rt.step(#{st})? {"
      keys = ks.each_with_index.map do |k, i|
        x = tmp
        # Rows grouped under nothing have nil for a key, which a hash of the program has no place for.
        emit "let .Some(#{x}) = cx.rt.col_#{k.type}(#{st}, #{i}) else { rt.Sqlite.reset(#{st})\nfail cx.rt.elsewhere(#{q("rows grouped by #{k.name}, some of them with none")}) }"
        @app.enum(c, k.name) ? hold(enum_value(x, [:enum, c, k.name]), :str) : V.new(x, k.type)
      end
      v = tmp
      emit "let .Some(#{v}) = cx.rt.col_#{value}(#{st}, #{ks.size}) else { rt.Sqlite.reset(#{st})\nfail cx.rt.elsewhere(\"a group whose #{n.name} is nothing\") }"
      hash_put(h, keys.size == 1 ? keys[0] : tuple(keys), V.new(v, value))
      emit "}"
      h
    end
  end
  class Compiler
    prepend Groups
  end
end
