# frozen_string_literal: true
# Small things of Ruby and Active Record that pages lean on:
#
# - record[:name] and record[name] (read_attribute): the column, read past nothing of the app's own. A name that is
#   worked out is read where the source shows every name it can be: a method that ends in `cond ? :a : :b`, however
#   it is reached. Any other name is Rails' to read.
# - nil.to_h and nil.to_a: the empty hash and the empty list.
# - `self` in a class of CurrentAttributes, and an empty list where one of several kinds is expected.
module Bor
  module Names
    # The texts and symbols an expression can come to, when the source spells them all out; nil when it does not.
    def written_ends(node, klass, single, depth = 0)
      return nil if depth > 4 || node.nil?
      case node
      when Prism::SymbolNode, Prism::StringNode then [node.unescaped]
      when Prism::ParenthesesNode, Prism::ElseNode then written_ends(node.is_a?(Prism::ElseNode) ? node.statements : node.body, klass, single, depth)
      when Prism::StatementsNode then node.body.size == 1 ? written_ends(node.body[0], klass, single, depth) : nil
      when Prism::IfNode, Prism::UnlessNode
        a = written_ends(node.statements, klass, single, depth)
        b = written_ends(node.is_a?(Prism::IfNode) ? node.subsequent : node.else_clause, klass, single, depth)
        a && b ? a + b : nil
      when Prism::CallNode
        return nil if node.block || klass.nil?
        r = node.receiver
        of_class = r.is_a?(Prism::CallNode) && r.name == :class && r.arguments.nil? && (r.receiver.nil? || r.receiver.is_a?(Prism::SelfNode))
        return nil unless r.nil? || r.is_a?(Prism::SelfNode) || of_class
        d = @app.find_def(klass, node.name, singleton: single || of_class)
        return nil unless d && d != :none && d.respond_to?(:node) && d.node.is_a?(Prism::DefNode)
        written_ends(d.node.body, klass, single || of_class, depth + 1)
      end
    rescue StandardError
      nil
    end

    def obj_call(me, n, args, used)
      c = me.type[1]
      return super unless %i[[] read_attribute].include?(n.name) && args.size == 1 && n.block.nil? && c.is_a?(String) && !@app.find_def(c, n.name)
      names = cols(c).map(&:name)
      read = lambda do |name|
        nope("#{c}##{name} read by its name, past a reader of the app's own", n) if @app.find_def(c, name.to_sym)
        nope("#{name}, which is no column of #{c}, read by its name", n) unless names.include?(name)
        typed_call(me, Hashes::Rewritten.new(n, [], nil, name.to_sym), [], true) || nope("#{c}##{name} read by its name", n)
      end
      k = expr(args[0])
      if (k.lit.is_a?(Symbol) || k.lit.is_a?(String)) && !k.parts
        # A written name is read as it was before (a column a query named among them); a column nothing read yet, here.
        return super unless names.include?(k.lit.to_s)
        r = super
        return r.nil? ? read.(k.lit.to_s) : r
      end
      ends = args[0].is_a?(Prism::Node) ? written_ends(args[0], @app.model(c), @fn.kind == :module) : nil
      nope("an attribute of #{c} read by a name that is worked out", n) unless ends && %i[sym str].include?(settle(k).type)
      me, k = held(me), held(settle(k))
      rows = ends.uniq.map { |name| code, v = lines { real(read.(name)) }; [name, code, v] }
      t = rows.map { _3.type }.reduce { |a, b| join(a, b) }
      r = tmp
      emit "let #{r}: #{blood(t)} = #{zero(t)}"
      rows.each_with_index do |(name, code, v), i|
        emit "#{"else " if i.positive?}if cx.rt.same(#{k.code}, #{text(name)}) {"
        @fn.lines.concat(code)
        emit "#{r} = #{coerce(v, t, n).code}" unless v.type == :never || v.type == :nil
        emit "}"
      end
      emit "else { fail cx.rt.elsewhere(\"an attribute read by a name the source does not show\") }"
      V.new(r, t)
    end

    # In a class of CurrentAttributes `self` is whoever the class hands its attributes out for: self.cart ||= {} is
    # Current.cart ||= {}.
    def current_self? = @fn.me.nil? && @fn.kind == :current && @fn.mod.is_a?(Class) && @fn.mod < ActiveSupport::CurrentAttributes
    def on_self_node(n) = current_self? ? V.new(nil, [:class, @fn.mod]) : super
    def on_call_or_write_node(n)
      r = super
      n.receiver.is_a?(Prism::SelfNode) && current_self? ? rooted(r, @fn.mod, n.read_name) : r
    end
    # [] where one of several kinds is expected, one of them a list: the empty list of that kind.
    def coerce(v, t, node = nil)
      if any?(t) && arr?(v.type) && v.type[1] == :nil && (ls = kinds_of(t).select { arr?(_1) }).size == 1
        return as_any(hold("#{arrays(ls[0][1])}_new([])", ls[0]), t)
      end
      super
    end

    # A hash made when the program runs is blank when nothing is in it; it, or a set, or nil where it is blank.
    def blank(v) = hash?(v.type) ? (void?(v.type[1]) ? "true" : "(#{hkeys(v)}.len() == 0)") : super
    def typed_call(me, n, args, used)
      return presence(held(settle(me))) if n.name == :presence && args.empty? && n.block.nil? && (set?(me.type) || hash?(me.type) || dhash?(me.type))
      # nil.to_a is the empty list also where what is asked is a list or nothing.
      if n.name == :to_a && args.empty? && n.block.nil? && opt?(me.type) && arr?(me.type[1]) && me.type[1][1] != :nil
        me = held(settle(me))
        fresh = hold("#{arrays(me.type[1][1])}_new([])", me.type[1])
        return hold("(match #{me.code} { .Some(x) => x, .None => #{fresh.code} })", me.type[1])
      end
      if me.type == :nil && args.empty? && n.block.nil?
        return V.new(nil, :options, {}) if n.name == :to_h
        return list_of([]) if n.name == :to_a
      end
      super
    end
  end
  class Compiler
    prepend Names
  end
end
