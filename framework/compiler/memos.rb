# def memo(key) = (@memo ||= {}).key?(key) ? @memo[key] : (@memo[key] = yield)
#
# One hash that keeps answers of every kind, each under a name the source spells out. As one hash, every answer would be
# of every kind. Where a class does nothing with such a hash but look up and keep by names written out, each name
# is a variable of its own: `@memo__key`.
module Bor
  module Memos
    ASKS = %i[[] key? has_key? include?].freeze
    def static?(v) = v.type == :memo_hash || super

    # The class whose variables these are, where that is one of the app's own objects or records.
    def memo_owner = @fn.me && @fn.me.type.is_a?(Array) && %i[inst obj].include?(@fn.me.type[0]) && %i[object model view].include?(@fn.kind) ? @app.const(@fn.me.type[1].to_s) : nil
    def memo_hash?(name)
      k = memo_owner
      return false unless k.is_a?(Class)
      (@memo_hashes ||= {}).fetch([k, name]) { @memo_hashes[[k, name]] = by_names_only?(k, name) }
    end

    # Every place the class's own files name the variable is one of these, and every name is written out: in the place
    # itself, or by all who call the method that is given it.
    def by_names_only?(k, name)
      files = k.ancestors.take_while { _1 != ActiveRecord::Base && _1 != Object }.flat_map do |m|
        own = m.instance_methods(false) + m.private_instance_methods(false)
        own.filter_map { m.instance_method(_1).source_location&.first }
      end.uniq.select { Bor.there?(_1) && _1.start_with?(Rails.root.to_s) }
      return false if files.empty? || files.size > 40
      seen, givers, trees = 0, {}, files.map { |f| (@memo_trees ||= {})[f] ||= Prism.parse_file(f).value }
      empty = ->(v) { v.is_a?(Prism::HashNode) && v.elements.empty? }
      named = lambda do |key, d|
        next true if key.is_a?(Prism::SymbolNode) && key.unescaped.match?(/\A[a-z_]\w*\z/)
        at = key.is_a?(Prism::LocalVariableReadNode) && d&.parameters && d.parameters.requireds.index { _1.is_a?(Prism::RequiredParameterNode) && _1.name == key.name }
        # Given to a method that yields, which is written out at each call, where the name is known.
        next false unless at && d.receiver.nil? && yields?(d.body)
        givers[d.name] = at
        true
      end
      ivar = ->(x) { x = x.body.body[0] if x.is_a?(Prism::ParenthesesNode) && x.body.is_a?(Prism::StatementsNode) && x.body.body.size == 1; x if x.respond_to?(:name) && x.name == name && (x.is_a?(Prism::InstanceVariableReadNode) || (x.is_a?(Prism::InstanceVariableOrWriteNode) && empty[x.value])) }
      ok = lambda do |x, d|
        next true if x.nil?
        d = x if x.is_a?(Prism::DefNode)
        case x
        when Prism::CallNode
          if x.receiver && ivar[x.receiver]
            args = x.arguments&.arguments.to_a
            next false unless x.block.nil? && !x.safe_navigation? && ((ASKS.include?(x.name) && args.size == 1) || (x.name == :[]= && args.size == 2)) && named[args[0], d]
            seen += 1
            next args.drop(1).all? { ok[_1, d] }
          end
        when Prism::IndexOrWriteNode
          if x.receiver && ivar[x.receiver]
            next false unless x.arguments&.arguments.to_a.size == 1 && x.block.nil? && named[x.arguments.arguments[0], d]
            seen += 1
            next ok[x.value, d]
          end
        # `@memo = later ? { later: 1 } : {}` where the object is made: what it starts with.
        when Prism::InstanceVariableWriteNode
          if x.name == name
            next false unless d&.name == :initialize && d.receiver.nil?
            parts = starts(x.value) or next false
            next parts.all? { |v| ok[v, d] }
          end
        # `@memo ||= {}` for nothing but to have it.
        when Prism::InstanceVariableOrWriteNode then next empty[x.value] if x.name == name
        else next false if x.respond_to?(:name) && x.name == name && x.class.name.include?("InstanceVariable")
        end
        x.compact_child_nodes.all? { ok[_1, d] }
      end
      return false unless trees.all? { ok[_1, nil] } && seen > 1
      calls = lambda do |x|
        next false if x.is_a?(Prism::CallNode) && (at = givers[x.name]) && !(x.receiver.nil? && x.block && (key = x.arguments&.arguments&.[](at)).is_a?(Prism::SymbolNode) && key.unescaped.match?(/\A[a-z_]\w*\z/))
        x.compact_child_nodes.all?(&calls)
      end
      trees.all?(&calls)
    end
    def yields?(x) = x.is_a?(Prism::YieldNode) || (!x.is_a?(Prism::DefNode) && x&.compact_child_nodes.to_a.any? { yields?(_1) })

    # All the code in a hash a memo starts with, or in a choice between two; nil for anything else.
    def starts(v)
      case v
      when Prism::HashNode then v.elements.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) && _1.key.unescaped.match?(/\A[a-z_]\w*\z/) } ? v.elements.map(&:value) : nil
      when Prism::IfNode
        sides = [v.statements, v.subsequent.is_a?(Prism::ElseNode) ? v.subsequent.statements : nil].map { |b| b&.body&.size == 1 ? starts(b.body[0]) : nil }
        sides.all? ? [v.predicate, *sides.flatten] : nil
      end
    end
    def start_with(name, v, at)
      return v.elements.each { |e| on_instance_variable_write_node(Write.new(:"#{name}__#{e.key.unescaped}", e.value, at)) } if v.is_a?(Prism::HashNode)
      c = truth(settle(expr(v.predicate)))
      yes, no = [v.statements, v.subsequent.statements].map { |b| lines { @fn.depth += 1; start_with(name, b.body[0], at); @fn.depth -= 1 }[0] }
      emit "if #{c} {"
      @fn.lines.concat(yes)
      emit "} else {"
      @fn.lines.concat(no)
      emit "}"
    end
    def on_instance_variable_write_node(n)
      return super unless n.is_a?(Prism::InstanceVariableWriteNode) && memo_hash?(n.name)
      start_with(n.name, n.value, n.location)
      V.new(nil, :memo_hash, n.name)
    end
    def on_instance_variable_read_node(n) = memo_hash?(n.name) ? V.new(nil, :memo_hash, n.name) : super
    def on_instance_variable_or_write_node(n) = memo_hash?(n.name) ? V.new(nil, :memo_hash, n.name) : super
    def memo_place(me, key, n)
      said = expr(key).lit
      nope("#{me.lit}[...] by a name that is worked out", n) unless said.is_a?(Symbol) && said.match?(/\A[a-z_]\w*\z/)
      "#{me.lit}__#{said}"
    end
    def on_index_or_write_node(n)
      me = n.receiver && n.arguments&.arguments&.size == 1 && (n.receiver.is_a?(Prism::InstanceVariableReadNode) || n.receiver.is_a?(Prism::ParenthesesNode)) ? expr(n.receiver) : nil
      return super unless me&.type == :memo_hash
      on_instance_variable_or_write_node(Write.new(memo_place(me, n.arguments.arguments[0], n).to_sym, n.value, n.location))
    end
    def typed_call(me, n, args, used)
      return super unless me.type == :memo_hash
      at = memo_place(me, args[0] || nope("`#{n.name}` on #{me.lit}", n), n)
      case n.name
      when :[] then expr(Prism.parse(at).value.statements.body[0])
      when :key?, :has_key?, :include? then expr(Prism.parse("defined?(#{at}) ? true : false").value.statements.body[0])
      when :[]= then on_instance_variable_write_node(Write.new(at.to_sym, args[1], n.location))
      else nope("`#{n.name}` on #{me.lit}", n) end
    end
  end
  class Compiler; prepend Memos; end
end
