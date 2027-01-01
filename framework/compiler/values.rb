module Bor
  # Values that only the app's own gems can give, such as what is left of a text after the HTML parser and a scrubber of
  # the app have been over it. The compiled page asks the app's Ruby for that one value and keeps it (Rt.ask, values.c,
  # bor_values.rb); the rest of the page stays compiled. Only what is made of its arguments alone may be asked for.
  module Values
    # What a scrubber may not look at: the answer is kept for as long as the process lives.
    CHANGING = %w[Current ENV Rails Time Date DateTime Random SecureRandom Process Thread Kernel File IO Dir ObjectSpace GC]
    ASKING = %i[rand sleep now current today params request session cookies controller read fetch_multi instance_variable_get send eval instance_eval]
    def made_of_its_input!(k, n)
      why = ((@pure ||= {})[k] ||= [begin
        file = Object.const_source_location(k.name)&.first
        next_up = k.superclass
        if file.nil? || !file.start_with?(@app.dir) then "which is not the app's"
        elsif next_up.name.start_with?("Rails::H", "Loofah::") == false then "whose parent is #{next_up}"
        else looks_beyond(Prism.parse_file(file).value, k) end
      end])[0]
      nope("#{k}, #{why}", n) if why
    end
    def looks_beyond(tree, k)
      found = nil
      walk = lambda do |x|
        break if found
        case x
        when Prism::ConstantReadNode, Prism::ConstantPathNode
          name = x.slice.delete_prefix("::")
          v = [k, *k.module_parents].lazy.map { |m| m.const_get(name) rescue nil }.find { !_1.nil? }
          next if v.equal?(k.superclass)
          found = "which reads #{name}" if CHANGING.include?(name.split("::").first) || (v.is_a?(Class) && ((defined?(ActiveRecord::Base) && v <= ActiveRecord::Base) || v <= ActiveSupport::CurrentAttributes))
          next
        when Prism::CallNode then found = "which asks for `#{x.name}`" if x.receiver.nil? && ASKING.include?(x.name)
        when Prism::GlobalVariableReadNode, Prism::ClassVariableReadNode, Prism::ClassVariableWriteNode, Prism::GlobalVariableWriteNode, Prism::XStringNode then found = "which keeps something of its own"
        end
        x.compact_child_nodes.each(&walk)
      end
      walk.(tree)
      found
    end

    # sanitize(html, scrubber: TheApps.new), sanitize(html, tags: [...], attributes: [...]), sanitize(html)
    def do_sanitize(n, args)
      return super if defined?(super) && !view?
      kw = args.last.is_a?(Prism::KeywordHashNode) ? args.last : nil
      nope("sanitize with this", n) unless args.size == (kw ? 2 : 1) && !args[0].is_a?(Prism::SplatNode) && defined?(Rails::HTML5::Sanitizer) && defined?(Nokogiri::HTML5)
      vendor = ActionView::Helpers::SanitizeHelper.sanitizer_vendor
      nope("sanitize by #{vendor}", n) unless vendor == Rails::HTML5::Sanitizer
      facts.same(["sanitizer"], "which sanitizer the app's helpers use")
      o = (kw&.elements || []).to_h { |a| a.is_a?(Prism::AssocNode) && a.key.is_a?(Prism::SymbolNode) ? [a.key.unescaped.to_sym, a.value] : nope("sanitize with options that are worked out", n) }
      kind, more = if (s = o[:scrubber]) && o.size == 1
        k = s.is_a?(Prism::CallNode) && s.name == :new && s.arguments.nil? && s.block.nil? && s.receiver && expr(s.receiver)
        nope("sanitize with a scrubber that is not a new one", n) unless k && k.type.is_a?(Array) && k.type[0] == :class && k.type[1].is_a?(Class) && k.type[1] <= Loofah::Scrubber
        made_of_its_input!(k.type[1], n)
        # The scrubber works in the page's language.
        ["scrub", [from_ruby(k.type[1].name), settle(by_lang { from_ruby(t_lang.to_s) })]]
      else
        nope("sanitize with #{(o.keys - %i[tags attributes]).join(", ")}", n) if (o.keys - %i[tags attributes]).any?
        lists = %i[tags attributes].map do |w|
          next from_ruby("") unless o[w]
          l = expr(o[w]).lit
          nope("sanitize with #{w} that are worked out", n) unless l.is_a?(Array) && l.any? && l.all? { |x| (x.is_a?(String) || x.is_a?(Symbol)) && !x.to_s.match?(/\s/) }
          from_ruby(l.join(" "))
        end
        ["sanitize", o.empty? ? [] : lists]
      end
      v = settle(expr(args[0]))
      return NIL if v.type == :nil
      nope("sanitize of #{show(v.type)}", n) unless %i[str safe].include?(bare(v.type))
      ask = ->(x) { "cx.rt.ask(#{q(kind)}, [#{[x, *more.map { settle(_1).code }].join(", ")}])?" }
      return hold(ask.(v.code), :safe) unless opt?(v.type)
      r, x = tmp, tmp
      emit "let #{r}: Option<rt.S> = .None"
      emit "if #{held(v).code} is .Some(#{x}) { #{r} = .Some(#{ask.(x)}) }"
      V.new(r, [:opt, :safe])
    end
    # number_to_human_size(bytes): asked of the app's Ruby, a value of its arguments and the page's language (Rails
    # rounds it to three figures as BigDecimal does). With options it is Rails'.
    def do_number_to_human_size(n, args)
      vals, o = arguments(args)
      nope("number_to_human_size with #{o.empty? ? "#{vals.size} things" : "options"}", n) unless vals.size == 1 && o.empty?
      v = settle(vals[0])
      return NIL if v.type == :nil
      nope("number_to_human_size of #{show(v.type)}", n) unless bare(v.type) == :int
      lang = settle(by_lang { from_ruby(t_lang.to_s) })
      ask = ->(x) { "cx.rt.ask(\"human_size\", [rt.w_int_text(mut cx.rt, #{x}), #{lang.code}])?" }
      return hold(ask.(v.code), :safe) unless opt?(v.type)
      r, x = tmp, tmp
      emit "let #{r}: Option<rt.S> = .None"
      emit "if #{held(v).code} is .Some(#{x}) { #{r} = .Some(#{ask.(x)}) }"
      V.new(r, [:opt, :safe])
    end
    NIL = V.new(".None", :nil).freeze
  end
  class Compiler
    prepend Values
  end
end
