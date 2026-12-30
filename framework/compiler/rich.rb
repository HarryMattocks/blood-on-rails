module Bor
  # Small things around values that may not be there: a hash or a list or nothing, as a hash or a list; keys left out by
  # a list of the running program; a pattern asked of a value of several kinds; a record's rich text, which most
  # records have none of.
  module Rich
    NIL = V.new(".None", :nil).freeze

    def typed_call(me, n, args, used)
      return own_controller_call(me, n, args, used) if me.type == :own_controller
      if me.type == [:opt, :rich_text] && args.empty? && !n.block && (r = rich_text_maybe(held(me), n)) then return r end
      # nil.to_h is {}, nil.to_a is [].
      if opt?(me.type) && args.empty? && !n.block && ((n.name == :to_h && hash?(me.type[1])) || (n.name == :to_a && arr?(me.type[1]) && me.type[1][1] != :nil))
        t = me.type[1]
        m, r, x = held(me), tmp, tmp
        code, none = lines { hash?(t) ? hash_new(t[1], t[2]) : new_list(t[1]) }
        emit "let #{r}: u32 = 0"
        emit "if #{m.code} is .Some(#{x}) { #{r} = #{x} } else {"
        @fn.lines.concat(code)
        emit "#{r} = #{none.code}"
        emit "}"
        return V.new(r, t)
      end
      super
    end

    def options_call(me, n, args, used)
      return hash_call(to_hash(me), n, args, used) if n.name == :except && args.size == 1 && args[0].is_a?(Prism::SplatNode) && me.lit && !(args[0].expression && expr(args[0].expression).lit.is_a?(Array))
      super
    end
    # Threads and what runs in them, queues, open files: things that go on, not values that stay as they are.
    def live?(x)
      return true if [Thread, IO, Thread::Queue, Thread::ConditionVariable].any? { _1 === x }
      defined?(Concurrent::Synchronization::Object) && x.class.name.to_s.start_with?("Concurrent::") && !x.instance_of?(Concurrent::Map)
    end
    # A constant like 300.. or a range of times: held with its ends, as one the source writes.
    def from_ruby(x)
      return nil if live?(x)
      v = super
      return v unless v.nil? && x.is_a?(Range)
      ends = [x.begin, x.end].map { |e| e.nil? ? NIL : from_ruby(e) || (return nil) }
      V.new(nil, :bounds, x.exclude_end? ? :without_end : nil, ends)
    end
    # `when /\Aplayer-(\d+)\z/` of a value that may be nil or no text at all: nil matches no pattern.
    def find_match(text, re_v, n, from = nil)
      text = settle(text) unless text.type == :nil
      return super unless any?(text.type)
      fan(text) { |x| x.type == :nil ? NIL : super(x, re_v, n, from) }
    end

    # `self.class` in a middleware: its own class, whose methods it may call.
    def free_call(n, args, used)
      if n.name == :class && n.receiver.is_a?(Prism::SelfNode) && args.empty? && n.block.nil? && @fn.kind == :middleware && @fn.mod.is_a?(Class) then return V.new(nil, [:class, @fn.mod]) end
      super
    end

    # A key that may be nil, alone: there is no such key, and what Rails makes of it is Rails'.
    def cache_part(v, n, inside)
      v = settle(v)
      return super if inside || !opt?(v.type)
      x = tmp
      emit "let .Some(#{x}) = #{held(v).code} else { fail cx.rt.elsewhere(\"nil as a cache key\") }"
      cache_part(V.new(x, v.type[1]), n, false)
    end

    # ---------- `controller`, in a page ----------

    def do_controller(n, args)
      return V.new(nil, :own_controller) if view? && args.empty? && @fn.raw_cls
      nope("`controller` here", n)
    end
    def own_controller_call(_me, n, args, used)
      k = Object.const_get(@fn.raw_cls)
      name = n.name
      if %i[send public_send __send__ respond_to?].include?(name)
        said = args[0] && known_text(expr(args[0])) or nope("`#{name}` on the controller, of a name that is worked out", n)
        all = name == :respond_to? && args[1] && expr(args[1]).lit == true
        note(:answers, said.to_sym)
        return from_ruby(k.public_method_defined?(said) || !!(all && (k.private_method_defined?(said) || k.method_defined?(said)))) if name == :respond_to?
        name, args = said.to_sym, args[1..]
      end
      return here(name) if Pages::HERE.key?(name) && args.empty?
      note(:own, name, :controller)
      d = @app.find_def(@fn.raw_cls, name) or nope("`#{name}` on the controller", n)
      vals, named = arguments(args)
      call_def(d, nil, vals, n, kind: :controller, mod: d.owner, named:)
    end

    # ---------- has_rich_text ----------

    # record.about: the text a record has beside its table. Compiled is that it has none, or an empty one; one with
    # something in it is written by Action Text.
    def static?(v) = v.type == :own_controller || super
    # Kept as the row it stands in, or none: a record always has its rich text, be it an empty one.
    def blood(t) = t == :rich_text ? "Option<u32>" : super
    def show(t) = { rich_text: "rich text", own_controller: "the controller" }[t] || super
    def obj_call(me, n, args, used)
      if args.empty? && !n.block && (r = rich_text_of(me.type[1], n.name)) && ((d = @app.find_def(me.type[1], n.name)).nil? || d.file.to_s.include?("action_text") || d.file.to_s.include?("actiontext"))
        row = association(held(me), r, n) || super(me, Hashes::Rewritten.new(n, [], nil, r.name), [], true) or nope("the rich text #{n.name}", n)
        return V.new(held(row).code, :rich_text)
      end
      super
    end
    def rich_text_of(c, name)
      return unless defined?(ActionText::RichText)
      k = @app.model(c)
      r = k.reflect_on_association(:"rich_text_#{name}")
      r if r && r.macro == :has_one && r.klass <= ActionText::RichText
    end
    def rich_text_call(me, n, args, _used)
      return nil unless args.empty? && n.block.nil?
      case n.name
      when :nil? then return from_ruby(false)
      when :present?, :blank?, :presence
        x = tmp
        emit "if #{held(me).code} is .Some(#{x}) { if #{pool("ActionText::RichText")}[#{x}.to_u64()].c_body is .Some(b#{x}) { if b#{x}.len() > 0 { fail cx.rt.elsewhere(\"a rich text with something in it\") } } }"
        return n.name == :presence ? NIL : from_ruby(n.name == :blank?)
      end
      nil
    end
    # record&.about: nothing where there is no record.
    def rich_text_maybe(me, n)
      return V.new("!(#{me.code}.is_some())", :bool) if n.name == :nil?
      return unless %i[present? blank? presence].include?(n.name)
      rich_text_call(hold("(match #{me.code} { .Some(x) => x, .None => Option<u32>.None })", :rich_text), n, [], true)
    end
    def truth(v) = v.type == :rich_text ? "true" : super
  end
  class Compiler
    prepend Rich
  end
end
