# frozen_string_literal: true
module Bor
  # record.association(:photo).loaded?, record.comments.loaded?: whether Rails would have the association read already.
  # An app decides by it what a page shows ("the board, where one was loaded"), so it is answered as Rails answers it
  # and not by what this program happens to have read. A record notes it for the names the app asks about (s_NAME):
  # 1 not loaded, 2 loaded (read since, named by includes or a preloader, given, or the owner it was found or made
  # through), 10 and more a has_many that was read: the query it gave, and 10; it is loaded once that has its rows.
  # Names included under another's (matches: :photo) go with the query: a record notes the query it came by (s_in: its
  # place and 1), and what is then read of it is told what the query included under that name. Where a thing is not
  # followed (names chosen while the program runs, or under one of several kinds) the request is Rails'.
  module ToldLoaded
    def said_names
      @said_names ||= Dir[Rails.root.join("app/**/*.{rb,erb}").to_s, Rails.root.join("lib/**/*.rb").to_s].flat_map { |f|
        t = File.read(f)
        next [] unless t.include?("loaded?")
        # Each name of a list written out whose block asks about the association it names
        # (`%i[room creator].all? { |name| message.association(name).loaded? }`).
        listed = t.scan(/%i\[([^\]]*)\]\s*\.\s*(?:all\?|any\?|none\?|each|select|filter|reject|map)\s*(?:\{|do)\s*\|(\w+)\|[^}]*?association\(\2\)\s*&?\.\s*loaded\?/m).flat_map { _1[0].split }
        t.scan(/association\(:(\w+)\)\s*&?\.\s*loaded\?|(\w+)&?\.loaded\?/).map { _1 || _2 } + listed
      }.to_h { [_1, true] }
    end
    def said?(c, name) = said_names.key?(name.to_s) && (r = @app.reflection(c.to_s, name.to_s)) && !r.polymorphic? ? r : nil
    def said_of(c) = @app.model(c).reflect_on_all_associations.select { said?(c, _1.name) }
    # What the record found calls the one it was found for, where the app asks about it.
    def back_of(r)
      back = r.inverse_of
      back if back && said?(r.klass.name, back.name)
    rescue NameError, ArgumentError
      nil
    end
    def said_mark(owner, name, to = 2) = emit("#{rec(owner)}.s_#{name} = #{to}")
    # From here on in this request it is not known of such a record: the marks are kept with the names queries include.
    NOBODY = "4294967295u32"
    def not_followed(c, name) = emit("cx.rt.preload.push((#{NOBODY}, #{text("#{c}.#{name}")}))")
    # A record made through its owner has that one; any other made here has nothing but what it is given.
    def told_maker(r, x)
      back = r && !r.polymorphic? && back_of(r)
      said_mark(x, back.name) if back
    end

    def struct(c)
      said = said_of(c)
      return super if said.empty? && !nests?(c)
      super.map { |l| l.sub("mask: rt.Bits = rt.Bits {}, ", "mask: rt.Bits = rt.Bits {}, #{said.map { "s_#{_1.name}: i64 = 1, " }.join}#{"s_in: u32 = 0, " if nests?(c)}") }
    end
    def nests?(c) = @types[[:says_under, c.to_s]]
    def assoc_set(me, r, v, node)
      me = held(me) if (said = said?(me.type[1], r.name))
      got = super
      said_mark(me, r.name) if said
      got
    end
    def write_load(c, name)
      said = said_of(c)
      return super if said.empty?
      super.map { |l| l.sub("{ saved: true, ", "{ saved: true, #{said.map { "s_#{_1.name}: 1, " }.join}") }
    end
    def preloads(c, list)
      super + told_rows(c).then { |l| l.empty? ? [] : ["for i in 0..#{list}[a.to_u64()].len() { let x = #{list}[a.to_u64()][i].to_u64()", *l, "}"] }
    end
    # What the record x is told by the query q.
    def told_rows(c)
      out = said_of(c).select { @types[[:says_loaded, c.to_s, _1.name]] }.map { |r| "if cx.rt.preloads(q, #{text("said:#{r.name}")}) { #{pool(c)}[x].s_#{r.name} = 2 }" }
      nests?(c) ? out << "if cx.rt.rel_nests(q) { #{pool(c)}[x].s_in = q + 1 }" : out
    end
    # The same for one record, and for the rows a query has already.
    def told_by(c)
      f = "told_#{flat(c)}"
      (@models_used ||= {})[c.to_s] = true
      @fns[[:model, f]] = [sig(f, ", me: u32, q: u32", "bool"), "let x = me.to_u64()", *told_rows(c), "true", "}"]
      f
    end

    # includes(...), preload(...): the names on the record itself are loaded with it, those under them with what is read.
    def wanted(c, v, n, &found)
      super
      told(c, v) { |path| found.("said:#{path}") }
    end
    # Yields each name the app asks about by its way from the record: "photo", "matches.photo". True where there was one.
    def told(c, v, way = "", &found)
      names = included_names(v)
      return not_followed("", "") if names.nil?
      names.count { |name, under|
        r = @app.reflection(c.to_s, name.to_s) or next
        own = [name, *(r.through_reflection? ? [r.through_reflection.name] : [])].uniq.select { said?(c, _1) }
        own.each do |w|
          learn([:says_loaded, c.to_s, w.to_sym], :bool)
          found.("#{way}#{w}")
        end
        next own.any? if under.nil?
        if r.polymorphic?
          flat_names(under).each { not_followed("", _1) if said_names.key?(_1.to_s) }
          next own.any?
        end
        deep = told(r.klass.name, under, "#{way}#{name}.", &found)
        learn([:says_under, c.to_s], :bool) if deep
        own.any? || deep
      }.positive?
    end
    def flat_names(v) = Array(included_names(v)).flat_map { |n, u| [n, *(u ? flat_names(u) : [])] }
    def preloader_call(me, n, args, used)
      got = super
      return got unless me.lit.is_a?(Owners::Loads) && n.name == :call && args.empty?
      recs = me.lit.records
      t = bare(recs.type)
      e = arr?(t) ? bare(t[1]) : nil
      return got unless e.is_a?(Array) && e[0] == :obj
      ways = []
      told(e[1], me.lit.names) { ways << _1 }
      return got if ways.empty?
      q = hold("cx.rt.rel()", [:rel, e[1]])
      ways.each { emit "cx.rt.preload.push((#{q.code}, #{text("said:#{_1}")}))" }
      one = lambda do |x|
        x = held(x)
        # It came by a query that said more: both are not kept.
        emit "if #{rec(x)}.s_in != 0 { #{said_under(ways).map { |w| "cx.rt.preload.push((#{NOBODY}, #{text(".#{w}")}))" }.join("\n")} }" if nests?(e[1]) && said_under(ways).any?
        was = nests?(e[1]) ? tmp : nil
        emit "let #{was}: u32 = #{rec(x)}.s_in" if was
        emit "let _ = #{told_by(e[1])}(mut cx, #{x.code}, #{q.code})?"
        emit "if #{was} != 0 { #{rec(x)}.s_in = #{was} }" if was
      end
      mark = ->(l) { walk(l) { |x| opt?(x.type) ? some(x) { |y| one.(y) } : one.(x) } }
      opt?(recs.type) ? some(recs) { |l| mark.(l) } : mark.(recs)
      got
    end
    def said_under(ways) = ways.select { _1.include?(".") }.map { _1.split(".").last }.uniq

    # Read, it is loaded; what it gives knows whose it is, where the two name one another.
    def obj_call(me, n, args, used)
      name = n.name.to_s
      if args.size == 1 && name.end_with?("=") && said?(me.type[1], name.chomp("="))
        me = held(me)
        v = super(me, n, args, used)
        said_mark(me, name.chomp("="))
        return v
      end
      c = me.type[1]
      r = args.empty? && !@app.find_def(c, n.name) ? @app.reflection(c, name) : nil
      return super unless r && (said?(c, name) || (!r.polymorphic? && (back_of(r) || nests?(c))))
      me = held(me)
      v = super(me, n, args, used)
      many = v.type.is_a?(Array) && v.type[0] == :rel && v.code
      if said?(c, name)
        s = "#{rec(me)}.s_#{name}"
        if many
          v = held(v)
          emit "if #{s} >= 10 && cx.rt.rels[(#{s} - 10).to_u64()].rows is .Some(_) { #{s} = 2 }"
          emit "if #{s} != 2 { #{s} = #{v.code}.to_i64() + 10 }"
        elsif !%i[has_many has_and_belongs_to_many].include?(r.macro) then said_mark(me, name)
        else emit "if #{s} == 1 { #{s} = 0 }" end
      end
      return v if r.polymorphic? || v.type == :nil
      to, back = r.klass.name, back_of(r)
      learn([:says_loaded, to.to_s, back.name], :bool) if back && many
      if many && v.type[1] == to
        v = held(v)
        # What the record's query included under this name, and its owner, are told to each record this one gives.
        emit "if !cx.rt.preloads(#{v.code}, #{text("said:#{back.name}")}) { cx.rt.preload.push((#{v.code}, #{text("said:#{back.name}")})) }" if back
        emit "if #{rec(me)}.s_in != 0 { cx.rt.preloads_under(#{rec(me)}.s_in - 1, #{text("said:#{name}.")}, #{v.code}) }" if nests?(c)
        if (back || nests?(c)) && (said_of(to).any? || nests?(to))
          list = arrays([:obj, to])
          emit "if cx.rt.rels[#{v.code}.to_u64()].rows is .Some(rs) { for i in 0..#{list}[rs.to_u64()].len() { let _ = #{told_by(to)}(mut cx, #{list}[rs.to_u64()][i], #{v.code})? } }"
        end
      elsif bare(v.type) == [:obj, to]
        v = held(v)
        each = lambda do |x|
          said_mark(x, back.name) if back
          next unless nests?(c) && (said_of(to).any? || nests?(to))
          emit "if #{rec(me)}.s_in != 0 {"
          q = hold("cx.rt.rel_under(#{rec(me)}.s_in - 1, #{text("said:#{name}.")})", [:rel, to])
          emit "if #{q.code} != #{NOBODY} { let _ = #{told_by(to)}(mut cx, #{x.code}, #{q.code})? }"
          emit "}"
        end
        opt?(v.type) ? some(v) { |x| each.(x) } : each.(v)
      elsif back then not_followed(to, back.name)
      end
      v
    end

    # However it is read: by its name, by delegate, by what hands it on.
    def association(me, r, n)
      return super unless me.type.is_a?(Array) && me.type[0] == :obj && %i[belongs_to has_one].include?(r.macro) && said?(me.type[1], r.name)
      me = held(me)
      v = super(me, r, n)
      said_mark(me, r.name)
      v
    end
    # Put among the others of an owner, it has that owner: which of them had it before is not followed.
    def rel_call(me, n, args, used)
      if %i[<< push append concat].include?(n.name) && (r = known_rel(me)&.assoc) && !r.polymorphic? && (back = back_of(r)) then not_followed(r.klass.name, back.name) end
      super
    end
    def association_of_call(me, n, args, used)
      _, owner, name = me.type
      r = owner.type.is_a?(Array) && owner.type[0] == :obj ? @app.reflection(owner.type[1], name.to_s) : nil
      if n.name == :loaded? && args.empty? && r
        nope("whether the association #{name} of #{owner.type[1]} is loaded", n) unless said?(owner.type[1], name)
        return told_loaded(held(owner), name, n)
      end
      return super unless r && said?(owner.type[1], name) && %i[target= loaded!].include?(n.name)
      owner = held(owner)
      v = super(V.new(nil, [:association_of, owner, name]), n, args, used)
      said_mark(owner, name)
      v
    end
    def told_loaded(owner, name, n)
      s = "#{rec(owner)}.s_#{name}"
      emit "if #{s} >= 10 { if cx.rt.rels[(#{s} - 10).to_u64()].rows is .Some(_) { #{s} = 2 } else { #{s} = 1 } }"
      doubts = ["#{owner.type[1]}.#{name}", ".#{name}", "."].map { "cx.rt.preloads(#{NOBODY}, #{text(_1)})" }.join(" || ")
      dim = "#{s} == 0 || (#{s} == 1 && (#{doubts}))"
      emit "if #{dim} { fail cx.rt.elsewhere(#{q("whether the association #{name} of #{owner.type[1]} is loaded, which is not followed here")}) }"
      hold("(#{s} == 2)", :bool)
    end

    # record.comments.loaded?: of the association, not of the query it stands for here.
    def on_call_node(n, used: true)
      r = n.receiver
      if n.name == :loaded? && n.arguments.nil? && n.block.nil? && !n.safe_navigation? && r.is_a?(Prism::CallNode) && r.arguments.nil? && r.block.nil? && !r.safe_navigation? && said_names.key?(r.name.to_s)
        unless r.receiver.nil? && @fn.vars.key?(r.name)
          owner = r.receiver.nil? ? @fn.me : settle(expr(r.receiver))
          owner = need(owner, r.name) if owner && opt?(owner.type)
          c = owner && owner.type.is_a?(Array) && owner.type[0] == :obj && owner.type[1]
          return told_loaded(held(owner), r.name, n) if c && said?(c, r.name) && !@app.find_def(c, r.name)
          # Worked out already: not a second time.
          if r.receiver
            it = given(owner, r)
            again = Hashes::Rewritten.new(r, [], nil, r.name)
            again.define_singleton_method(:receiver) { it }
            v = settle(typed_call(owner, again, [], true) || nope("`#{r.name}` on #{show(owner.type)}", n))
            v = need(v, :loaded?) if opt?(v.type)
            return typed_call(v, n, [], used) || nope("`loaded?` on #{show(v.type)}", n)
          end
        end
      end
      super
    end
  end
  class Compiler
    prepend ToldLoaded
  end
end
