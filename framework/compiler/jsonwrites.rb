# frozen_string_literal: true
# A hash read from JSON, changed. Compiled code holds such a value as its text, so a change makes a new text:
# `merge` gives a new hash anyway, and `h["k"] = v` is taken only where nothing else can hold the same hash (it was
# made just before, by stringify_keys, dup, merge and the like, and has been handed to nobody since). Anything else,
# such as the hash of a record's column changed where it stands, is Rails'.
module Bor
  module JsonWrites
    FRESH = %i[stringify_keys deep_stringify_keys dup deep_dup merge slice except compact].freeze
    QUIET = %i[[] []= key? has_key? include? member? dig fetch present? blank? empty? any? size length count keys].freeze
    def json_call(me, n, args, used)
      return super unless me.type == :json && n.block.nil?
      case n.name
      when :merge
        return super unless args.size == 1
        me = held(me)
        return hold("rt.w_json_merge(mut cx.rt, #{me.code}, #{json_other(args[0], n).code})?", :json)
      when :[]=
        return super unless args.size == 2
        name = unshared_local(n)
        var = @fn.vars[name]
        # A local first written under a condition is nothing until then.
        nope("`[]=` on a JSON value kept as #{show(var&.type)}", n) unless var && (var.type == :json || var.type == [:opt, :json])
        me = held(me)
        k = settle(expr(args[0]))
        nope("a JSON value given a key that is #{show(k.type)}", n) unless k.type == :str
        v = settle(expr(args[1]))
        put = "rt.w_json_put(mut cx.rt, #{me.code}, #{k.code}, #{json_piece(v, n)})?"
        emit "#{var.code} = #{var.type == :json ? put : "Option.Some(#{put})"}"
        return v
      end
      super
    end
    # nil has no merge: NoMethodError, as in Ruby.
    # JSON.generate(value) of what was read from JSON.
    def class_call(me, n, args, used)
      return super unless me.type[1] == JSON && n.name == :generate && args.size == 1 && n.block.nil? && !args[0].is_a?(Prism::KeywordHashNode)
      v = settle(expr(args[0]))
      return hold("rt.w_json_generate(mut cx.rt, Option.Some(#{v.code}))?", :str) if v.type == :json
      return hold("rt.w_json_generate(mut cx.rt, #{v.code})?", :str) if v.type == [:opt, :json]
      super
    end
    def typed_call(me, n, args, used)
      return super unless n.name == :merge && me.type == [:opt, :json] && args.size == 1 && n.block.nil?
      json_call(need(me, n.name), n, args, used)
    end
    # What a hash is merged with: another hash from JSON, or pairs written here with texts for keys.
    def json_other(arg, n)
      if arg.is_a?(Prism::KeywordHashNode) || arg.is_a?(Prism::HashNode)
        nope("merge of a JSON value with keys that are not written texts", n) unless arg.elements.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::StringNode) }
        acc = text("{}")
        arg.elements.each do |e|
          v = settle(expr(e.value))
          acc = hold("rt.w_json_put(mut cx.rt, #{acc}, #{text(e.key.unescaped)}, #{json_piece(v, n)})?", :json).code
        end
        return V.new(acc, :json)
      end
      v = settle(expr(arg))
      # Ruby has its own error for a hash merged with nil: Rails raises it.
      v = hold("(#{v.code} ?? fail cx.rt.elsewhere(\"a hash merged with nil\"))", :json) if v.type == [:opt, :json]
      nope("merge of a JSON value with #{show(v.type)}", n) unless v.type == :json
      v
    end
    # A value as JSON says it: nothing is null.
    def json_piece(v, n)
      t = v.type
      return "Option<rt.S>.None" if t == :nil
      if opt?(t)
        r, x = tmp, tmp
        code, inner = lines { json_piece(V.new(x, bare(t)), n) }
        emit "let #{r}: Option<rt.S> = .None"
        emit "if #{v.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "#{r} = #{inner}"
        emit "}"
        return r
      end
      # One of several kinds: each as JSON says it.
      return fan(held(v)) { |x| V.new(json_piece(x, n), [:opt, :str]) }.code if any?(t)
      # A hash with texts or symbols for keys: its pairs, in their order.
      if hash?(t)
        return "Option.Some(#{text("{}")})" if void?(t[1])
        nope("a JSON value given #{show(t)}", n) unless %i[str sym].include?(t[1])
        # Its names and what stands under them are gathered, and written once at the end: a hash has each name once.
        ks, vs = new_list(:str), new_list([:opt, :str])
        walk(held(v)) do |k, x|
          piece = x.type == :nil || void?(t[2]) ? "Option<rt.S>.None" : json_piece(x, n)
          emit "#{slot(arrays(:str), ks)}.push(#{k.code})"
          emit "#{slot(arrays([:opt, :str]), vs)}.push(#{piece})"
        end
        return hold("Option.Some(rt.w_json_object(mut cx.rt, #{slot(arrays(:str), ks)}.clone(), #{slot(arrays([:opt, :str]), vs)}.clone()))", [:opt, :str]).code
      end
      # A date is its day, whoever writes the JSON afterwards. A time is not given a text here: to_json writes it one
      # way (the moment to the millisecond) and JSON.generate another (to_s), and which is to come is not known yet.
      if t == :date then return hold("Option.Some(rt.w_json_quote(mut cx.rt, #{settle(V.new(nil, :str, nil, [v])).code}))", [:opt, :str]).code end
      case t
      when :json then "Option.Some(#{v.code})"
      when :str, :safe then hold("Option.Some(rt.w_json_quote(mut cx.rt, #{v.code}))", [:opt, :str]).code
      when :int
        return "Option.Some(#{text(v.lit.to_s)})" if v.lit.is_a?(Integer)
        i = hold(v.code, :int)
        hold("Option.Some(cx.rt.str(\"${#{i.code}}\"))", [:opt, :str]).code
      when :bool then "Option.Some(if #{v.code} { #{text("true")} } else { #{text("false")} })"
      else nope("a JSON value given #{show(t)}", n)
      end
    end
    # The local a `[]=` changes, when the hash in it is its own: written once before, from a call that makes a new
    # hash, and since then only asked.
    def unshared_local(n)
      r = n.receiver
      nope("`[]=` on a JSON value that is not kept in a local", n) unless r.is_a?(Prism::LocalVariableReadNode) && @fn.def_node
      at = n.location.start_offset
      scope = @fn.def_node
      inside = ->(x) { x.location.start_offset <= at && at < x.location.end_offset }
      walk = ->(x) { x.compact_child_nodes.each { |c| next unless inside.(c); scope = c if c.is_a?(Prism::BlockNode) || c.is_a?(Prism::LambdaNode) || c.is_a?(Prism::DefNode); walk.(c) } }
      walk.(scope)
      found = false
      made = nil
      seen = ->(x, deep, loop) do
        case x
        when Prism::WhileNode, Prism::UntilNode, Prism::ForNode then loop = true
        when Prism::RetryNode, Prism::RedoNode then nope("`[]=` on a JSON value where the code may run again", n)
        when Prism::LocalVariableWriteNode
          if x.name == r.name
            nope("`[]=` on a JSON value written inside a block or a loop", n) if deep || loop
            made = x if x.location.start_offset < at && (made.nil? || x.location.start_offset > made.location.start_offset)
            nope("`[]=` on a JSON value written again later", n) if x.location.start_offset > at
          end
        when Prism::LocalVariableOrWriteNode, Prism::LocalVariableAndWriteNode, Prism::LocalVariableOperatorWriteNode, Prism::LocalVariableTargetNode
          nope("`[]=` on a JSON value written in more than one way", n) if x.name == r.name
        when Prism::CallNode
          found = true if x.location.start_offset == at && x.name == :[]= && x.slice == n.slice
          nope("`[]=` on a JSON value inside a loop", n) if found && loop && x.location.start_offset == at
        end
        x.compact_child_nodes.each do |c|
          inner = deep || c.is_a?(Prism::BlockNode) || c.is_a?(Prism::LambdaNode) || c.is_a?(Prism::DefNode)
          if c.is_a?(Prism::LocalVariableReadNode) && c.name == r.name && made && c.location.start_offset > made.value.location.end_offset && c.location.start_offset <= at
            quiet = x.is_a?(Prism::CallNode) && x.receiver.equal?(c) && QUIET.include?(x.name) && !x.safe_navigation? && x.block.nil?
            nope("`[]=` on a JSON value that something else may hold too", n) unless quiet && !inner
          end
          seen.(c, inner, loop)
        end
      end
      seen.(scope, false, false)
      nope("`[]=` on a JSON value in code that was written anew", n) unless found
      # Written in the same run of statements, before: whatever leads here has passed it.
      run = nil
      find = ->(x) { run = x if x.is_a?(Prism::StatementsNode) && x.body.any? { _1.equal?(made) }; x.compact_child_nodes.each(&find) }
      find.(scope) if made
      nope("`[]=` on a JSON value that is not always made anew", n) unless run && run.location.start_offset <= at && at < run.location.end_offset
      v = made.value
      fresh = v.is_a?(Prism::CallNode) && ((FRESH.include?(v.name) && v.receiver) || (v.name == :parse && v.receiver&.slice == "JSON"))
      nope("`[]=` on a JSON value that something else may hold too", n) unless fresh
      r.name
    end
  end
  class Compiler
    prepend JsonWrites
  end
end
