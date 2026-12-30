module Bor
  # Small things around values that may not be there: a hash or a list or nothing, as a hash or a list; keys left out by
  # a list of the running program; a pattern asked of a value of several kinds; a record's rich text, which most
  # records have none of.
  module Rich
    NIL = V.new(".None", :nil).freeze

    def typed_call(me, n, args, used)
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
    # A constant like 300.. or a range of times: held with its ends, as one the source writes.
    def from_ruby(x)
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

    # ---------- has_rich_text ----------

    # record.about: the text a record has beside its table. Compiled is that it has none, or an empty one; one with
    # something in it is written by Action Text.
    def static?(v) = v.type == :rich_text || super
    def show(t) = t == :rich_text ? "rich text" : super
    def obj_call(me, n, args, used)
      if args.empty? && !n.block && (r = rich_text_of(me.type[1], n.name)) && !@app.find_def(me.type[1], n.name)
        row = association(held(me), r, n) || super(me, Hashes::Rewritten.new(n, [], nil, r.name), [], true) or nope("the rich text #{n.name}", n)
        return V.new(held(row).code, :rich_text, r.klass.name)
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
      when :present?, :blank?
        x = tmp
        emit "if #{me.code} is .Some(#{x}) { if #{pool(me.lit)}[#{x}.to_u64()].c_body is .Some(b#{x}) { if b#{x}.len() > 0 { fail cx.rt.elsewhere(\"a rich text with something in it\") } } }"
        return from_ruby(n.name == :blank?)
      when :presence
        rich_text_call(me, Hashes::Rewritten.new(n, [], nil, :present?), [], true)
        return NIL
      end
      nil
    end
    def truth(v) = v.type == :rich_text ? "true" : super
  end
  class Compiler
    prepend Rich
  end
end
