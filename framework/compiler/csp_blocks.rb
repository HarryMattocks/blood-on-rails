module Bor
  # `content_security_policy if: ... do |policy| ... end` in a controller, and `content_security_policy false`: Rails
  # runs the block on a copy of the request's policy and the middleware writes that one. Here the block sets
  # directives for the request (Rt.csp_set), and the header the app's policy gives has those put in where they stand,
  # as the middleware builds it. What the block may read of the policy is a directive's sources (`directives[name]`):
  # as a controller set them, or as the app's policy has them, asked at the start; one with code among its sources
  # is not read here.
  module CspBlocks
    NIL = V.new(".None", :nil).freeze
    def blood(t) = %i[csp_policy csp_dirs].include?(t) ? "i64" : super
    def zero(t) = %i[csp_policy csp_dirs].include?(t) ? zero(:int) : super
    def show(t) = t == :csp_policy ? "the request's content security policy" : t == :csp_dirs ? "the directives of a content security policy" : super

    # The request's policy: there where the app has one, until a controller turns it off.
    def request_csp(n)
      return NIL unless @app.config.content_security_policy
      facts.same(["csp", "shape"], "the shape of the content security policy")
      hold("(if cx.rt.csp_off { Option<i64>.None } else { Option<i64>.Some(0) })", [:opt, :csp_policy])
    end

    # The callback `content_security_policy` makes (actionpack, metal/content_security_policy.rb).
    def csp_callback(filter, k)
      b = filter.binding
      raise Unsupported.new("content_security_policy_report_only in a controller", k.name) unless b.local_variable_defined?(:enabled) && b.local_variable_defined?(:block)
      enabled, block = b.local_variable_get(:enabled), b.local_variable_get(:block)
      lambda do
        if block
          raise Unsupported.new("a policy a controller makes where the app has none", k.name) unless @app.config.content_security_policy
          facts.same(["csp", "shape"], "the shape of the content security policy")
          emit "if cx.rt.csp_off { fail cx.rt.elsewhere(\"a policy made again after a controller turned it off\") }"
          node, at = @app.lambda_node(block)
          p = node.parameters&.parameters&.requireds&.first
          names = closed_over(block, node)
          names[p.name] = V.new("0", :csp_policy) if p.respond_to?(:name)
          with_ctx({ file: at, mod: @app.module_at(block.source_location) || k }) { scope(names) { body(node.body) } }
        end
        emit "cx.rt.csp_off = true" unless enabled
        NIL
      end
    end

    def csp_policy_call(_me, n, args, _used)
      return V.new("0", :csp_dirs) if n.name == :directives && args.empty?
      d = ActionDispatch::ContentSecurityPolicy.const_get(:DIRECTIVES)[n.name] or nope("`#{n.name}` on a content security policy", n)
      nope("#{n.name} with a block", n) if n.block
      first = args[0] && (args[0].is_a?(Prism::NilNode) || args[0].is_a?(Prism::FalseNode))
      if args.empty? || first
        emit "cx.rt.csp_drop(#{q(d)})"
        return NIL
      end
      parts = args.map do |a|
        if a.is_a?(Prism::SymbolNode)
          m = ActionDispatch::ContentSecurityPolicy.const_get(:MAPPINGS)[a.unescaped.to_sym] or nope("the source #{a.slice}", a)
          text(m)
        else
          v = need(settle(expr(a)), n.name)
          nope("a source of #{show(v.type)}", a) unless %i[str safe].include?(v.type)
          "cx.rt.csp_mapped(#{v.code})"
        end
      end
      emit "cx.rt.csp_put(#{q(d)}, [#{parts.join(", ")}], #{nonce_here?(d)})"
      NIL
    end
    def csp_dirs_call(_me, n, args, _used)
      key = args[0] && expr(args[0]).lit
      nope("a directive that is worked out", n) unless key.is_a?(String) && key.match?(/\A[a-z-]+\z/)
      case n.name
      when :[]
        now = @app.config.content_security_policy.directives[key]
        nope("#{key}, which has code among its sources", n) if now.is_a?(Array) && now.any?(Proc)
        start = if now.is_a?(Array)
                  i = facts.value(["csp_sources", key], "the sources of #{key}") or nope("the sources of #{key}", n)
                  "Option<Vec<rt.S>>.Some(cx.facts.list(#{i}))"
                else
                  facts.same(["csp_sources", key], "the sources of #{key}")
                  "Option<Vec<rt.S>>.None"
                end
        arrays(:str)
        got = tmp
        emit "let #{got} = cx.rt.csp_list(#{q(key)}, #{start})"
        hold("(if #{got} is .Some(l) { Option<u32>.Some(Vec_new_rt_s(mut cx.a_rt_s, l)) } else { .None })", [:opt, [:arr, :str]])
      when :[]=
        v = need(settle(expr(args[1])), n.name)
        if v.type == :nil
          emit "cx.rt.csp_drop(#{q(key)})"
          return v
        end
        nope("#{show(v.type)} as the sources of #{key}", n) unless v.type == [:arr, :str] || v.type == [:arr, :nil]
        list = v.type == [:arr, :nil] ? "[]" : "cx.a_rt_s[#{held(v).code}.to_u64()].clone()"
        emit "cx.rt.csp_put(#{q(key)}, #{list}, #{nonce_here?(key)})"
        v
      else nope("`#{n.name}` on the directives of a content security policy", n)
      end
    end
    # Whether the nonce goes with the directive, as the middleware asks it.
    def nonce_here?(d)
      c = @app.config
      return false unless c.content_security_policy_nonce_generator
      (c.content_security_policy_nonce_directives || %w[script-src style-src]).include?(d)
    end
  end
  module Facts::Asks
    module_function
    def csp_sources(app, name)
      s = app.config.content_security_policy&.directives&.[](name)
      s.is_a?(Array) ? s.map(&:to_s) : nil
    end
  end
  class Compiler
    prepend CspBlocks
  end
end
