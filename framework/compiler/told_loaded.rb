# frozen_string_literal: true
module Bor
  # record.association(:photo).loaded?, record.comments.loaded?: whether Rails would have the association read already.
  # An app decides by it what a page shows ("the board, where one was loaded"), so it is answered as Rails answers it
  # and not by what this program happens to have read. A record notes it for the names the app asks about (s_NAME):
  # 1 not loaded, 2 loaded (read since, named by includes or a preloader, given, or the owner it was found or made
  # through), and 0 where that is not followed: a has_many that was read (its where asks no more than that, its each
  # loads it). Names included under another's are a mark of the request. Where it is not known, the request is Rails'.
  module ToldLoaded
    def said_names
      @said_names ||= Dir[Rails.root.join("app/**/*.{rb,erb}").to_s, Rails.root.join("lib/**/*.rb").to_s].flat_map { |f|
        t = File.read(f)
        t.include?("loaded?") ? t.scan(/association\(:(\w+)\)\s*&?\.\s*loaded\?|(\w+)&?\.loaded\?/).map { _1 || _2 } : []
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
      return super if said.empty?
      super.map { |l| l.sub("mask: rt.Bits = rt.Bits {}, ", "mask: rt.Bits = rt.Bits {}, #{said.map { "s_#{_1.name}: i64 = 1, " }.join}") }
    end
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
      super + said_of(c).select { @types[[:says_loaded, c.to_s, _1.name]] }.flat_map do |r|
        ["if cx.rt.preloads(q, #{text("said:#{r.name}")}) { for i in 0..#{list}[a.to_u64()].len() { #{pool(c)}[#{list}[a.to_u64()][i].to_u64()].s_#{r.name} = 2 } }"]
      end
    end

    # includes(...), preload(...): the names on the record itself are loaded with it; those under them are not followed.
    def wanted(c, v, n, &found)
      super
      told(c, v) do |name|
        learn([:says_loaded, c.to_s, name.to_sym], :bool)
        found.("said:#{name}")
      end
    end
    def told(c, v, top = true, &found)
      names = included_names(v)
      return not_followed("", "") if names.nil?
      names.each do |name, under|
        r = @app.reflection(c.to_s, name.to_s) or next
        [name, *(r.through_reflection? ? [r.through_reflection.name] : [])].each do |w|
          next unless said?(c, w)
          top ? found.(w) : not_followed(c, w)
        end
        if r.polymorphic?
          not_followed("", "") if under
        else
          told(r.klass.name, under, false, &found) if under
        end
      end
    end
    def preloader_call(me, n, args, used)
      got = super
      return got unless me.lit.is_a?(Owners::Loads) && n.name == :call && args.empty?
      recs = me.lit.records
      t = bare(recs.type)
      e = arr?(t) ? bare(t[1]) : nil
      return got unless e.is_a?(Array) && e[0] == :obj
      told(e[1], me.lit.names) do |name|
        mark = ->(l) { walk(l) { |x| opt?(x.type) ? some(x) { |y| said_mark(y, name) } : said_mark(held(x), name) } }
        opt?(recs.type) ? some(recs) { |l| mark.(l) } : mark.(recs)
      end
      got
    end

    # Read, it is loaded; what it gives knows whose it is, where the two name one another.
    def obj_call(me, n, args, used)
      name = n.name.to_s
      if args.size == 1 && name.end_with?("=") && said?(me.type[1], name.chomp("="))
        me = held(me)
        v = super(me, n, args, used)
        said_mark(me, name.chomp("="))
        return v
      end
      r = args.empty? && !@app.find_def(me.type[1], n.name) ? @app.reflection(me.type[1], name) : nil
      return super unless r && (said?(me.type[1], name) || (!r.polymorphic? && back_of(r)))
      me = held(me)
      v = super(me, n, args, used)
      if said?(me.type[1], name)
        r.macro == :has_many || r.macro == :has_and_belongs_to_many ? emit("if #{rec(me)}.s_#{name} == 1 { #{rec(me)}.s_#{name} = 0 }") : said_mark(me, name)
      end
      if !r.polymorphic? && (back = back_of(r))
        if bare(v.type) == [:obj, r.klass.name]
          v = held(v)
          opt?(v.type) ? some(v) { |x| said_mark(x, back.name) } : said_mark(v, back.name)
        elsif v.type == [:rel, r.klass.name] && v.code
          # A query of the record's own: each record it gives has its owner already, whatever is asked of it further.
          v = held(v)
          learn([:says_loaded, r.klass.name.to_s, back.name], :bool)
          emit "if !cx.rt.preloads(#{v.code}, #{text("said:#{back.name}")}) { cx.rt.preload.push((#{v.code}, #{text("said:#{back.name}")})) }"
        elsif v.type != :nil
          not_followed(r.klass.name, back.name)
        end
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
      dim = "#{s} == 0 || (#{s} == 1 && (cx.rt.preloads(#{NOBODY}, #{text("#{owner.type[1]}.#{name}")}) || cx.rt.preloads(#{NOBODY}, #{text(".")})))"
      emit "if #{dim} { fail cx.rt.elsewhere(#{q("whether the association #{name} of #{owner.type[1]} is loaded, which is not followed here")}) }"
      hold("(#{s} == 2)", :bool)
    end

    # record.comments.loaded?: of the association, not of the query it stands for here.
    def on_call_node(n, used: true)
      r = n.receiver
      if n.name == :loaded? && n.arguments.nil? && n.block.nil? && !n.safe_navigation? && r.is_a?(Prism::CallNode) && r.arguments.nil? && r.block.nil? && !r.safe_navigation? && said_names.key?(r.name.to_s)
        owner = r.receiver.nil? ? @fn.me : r.receiver.is_a?(Prism::LocalVariableReadNode) || r.receiver.is_a?(Prism::InstanceVariableReadNode) ? settle(expr(r.receiver)) : nil
        c = owner && owner.type.is_a?(Array) && owner.type[0] == :obj && owner.type[1]
        return told_loaded(held(owner), r.name, n) if c && said?(c, r.name) && !@app.find_def(c, r.name) && !@fn.vars.key?(r.name)
      end
      super
    end
  end
  class Compiler
    prepend ToldLoaded
  end
end
