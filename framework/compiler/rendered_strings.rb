# frozen_string_literal: true
module Bor
  # What a controller does with a page by hand, as Rails does it:
  # - render_to_string(:action): the action's template in its layout, as a text; nothing is sent, and the answer's
  #   kind, status and whether it is done are left as they were.
  # - fresh_when(etag: x, template: false): no_store taken out of the rules of the answer, the weak ETag made of x and
  #   of what the controller's own etaggers give (ActiveSupport::Cache.expand_cache_key of them, nil left out, its
  #   digest as Rails' hash_digest_class makes it), and a 304 where the request names that mark (request.fresh?).
  # - performed?, response.content_type = "type", self.response_body = text.
  module RenderedStrings
    NIL = V.new(".None", :nil).freeze
    def do_render_to_string(n, args)
      name = args.size == 1 && (args[0].is_a?(Prism::SymbolNode) || args[0].is_a?(Prism::StringNode)) ? args[0].unescaped : nil
      return super unless @fn.kind == :controller && name && !name.include?("/")
      kind, done, status, vary = tmp, tmp, tmp, tmp
      emit "let #{kind} = cx.rt.ctype.clone()"
      emit "let #{done} = cx.rt.performed"
      emit "let #{status} = cx.rt.status"
      emit "let #{vary} = cx.rt.vary"
      v = capture { show_template("#{folder}/#{name}", n) }
      emit "cx.rt.ctype = #{kind}"
      emit "cx.rt.performed = #{done}"
      emit "cx.rt.status = #{status}"
      # (Only a render says what the answer varies by.)
      emit "cx.rt.vary = #{vary}"
      v
    end

    def do_performed?(n, args) = args.empty? && @fn.kind == :controller ? V.new("cx.rt.performed", :bool) : nope("performed? here", n)

    IMPORTMAP_FRESHNESS = %w[6e6978a6a949f58c].freeze
    ETAG_DIGESTS = { "OpenSSL::Digest::SHA256" => true, "Digest::SHA256" => true }.freeze
    def do_fresh_when(n, args)
      nope("fresh_when here", n) unless @fn.kind == :controller
      vals, o = arguments(args)
      nope("fresh_when of a record", n) unless vals.empty?
      nope("fresh_when with #{(o.keys - %i[etag template]).join(", ")}", n) unless (o.keys - %i[etag template]).empty? && o.key?(:etag)
      nope("fresh_when with the template's digest in its mark", n) unless o[:template]&.lit == false
      nope("an ETag made by #{ActiveSupport::Digest.hash_digest_class}", n) unless ETAG_DIGESTS[ActiveSupport::Digest.hash_digest_class.name]
      facts.same(["etag_digest"], "the digest ETags are made with")
      k = Object.const_get(@fn.raw_cls)
      options = V.new(nil, :options, { last_modified: NIL, public: from_ruby(false), template: from_ruby(false) })
      parts = [settle(o[:etag])]
      k.etaggers.each do |l|
        file = l.source_location&.first.to_s
        # Rails' own: the template's digest, which template: false leaves out; the flash, where there is one.
        next if file.end_with?("etag_with_template_digest.rb")
        if file.end_with?("etag_with_flash.rb")
          emit "if cx.rt.flash.len() > 0 || cx.rt.flash_now.len() > 0 { fail cx.rt.elsewhere(\"an ETag made with the flash\") }"
          next
        end
        # importmap-rails' stale_when_importmap_changes: the map's digest for a page in HTML. The map and the addresses
        # of its files are the same for every request, so the digest is taken here and checked at each start. Known
        # by the digest of the file it is written in.
        if file.end_with?("/importmap/freshness.rb") && IMPORTMAP_FRESHNESS.include?(Digest::SHA256.file(file).hexdigest[0, 16])
          facts.same(["importmap_digest"], "the digest of the import map")
          d = Facts::Asks.importmap_digest(nil)
          html = settle(with_ctx({ file: @fn.file, mod: k, kind: :controller, me: nil }) { expr(Prism.parse("request.format&.html?").value.statements.body[0]) })
          parts << hold("(if #{truth(html)} { Option<rt.S>.Some(#{text(d)}) } else { Option<rt.S>.None })", [:opt, :str])
          next
        end
        nope("an etagger of #{file[%r{/gems/([^/]+)/}, 1] || "Rails"}", n) if @app.framework?(file)
        node, at = @app.lambda_node(l)
        ps = node.parameters.respond_to?(:parameters) ? node.parameters.parameters : nil
        given = ps && ps.requireds.any? ? { ps.requireds[0].name => options } : {}
        parts << with_ctx({ file: at, mod: @app.module_at(l.source_location) || k, kind: :controller, me: nil }) { scope(closed_over(l, node).merge(given)) { settle(body(node.body)) } }
      end
      # expand_cache_key: RAILS_CACHE_ID or RAILS_APP_VERSION and a stroke in front, then what is not nil, with strokes.
      key, first, id = tmp, tmp, tmp
      a, b = env("RAILS_CACHE_ID", n), env("RAILS_APP_VERSION", n)
      emit "let #{id}: Option<rt.S> = match #{a.code} { .Some(x) => .Some(x), .None => #{b.code} }"
      emit "let #{key} = std.bytes.Bytes.new()"
      emit "if #{id} is .Some(x) { #{key}.push_str(cx.rt.owned(x))\n#{key}.push_str(\"/\") }"
      emit "let #{first} = true"
      parts.each do |v|
        put = lambda do |x|
          t = case x.type
              when :str, :safe then x
              when :sym then V.new(x.code, :str)
              when :int then settle(V.new(nil, :str, nil, [x]))
              else nope("an ETag made with #{show(x.type)}", n)
              end
          emit "if !#{first} { #{key}.push_str(\"/\") }"
          emit "#{first} = false"
          emit "#{key}.push_str(cx.rt.owned(#{t.code}))"
        end
        next if v.type == :nil
        if opt?(v.type) && !any?(v.type)
          x = tmp
          emit "if #{held(v).code} is .Some(#{x}) {"
          put.(V.new(x, v.type[1]))
          emit "}"
        else
          nope("an ETag made with #{show(v.type)}", n) if any?(v.type)
          put.(held(v))
        end
      end
      tag = hold("cx.rt.str(\"W/\\\"${cx.rt.owned(cx.rt.sha256(cx.rt.str(#{key}.into_str_lossy()), true))[0..32].clone()}\\\"\")", :str)
      emit "cx.rt.cc[3] = 0 - 2"
      emit "cx.rt.head_set(\"etag\", #{tag.code})?"
      emit "if cx.rt.fresh_by_mark()? {"
      do_head(n, [Prism.parse(":not_modified").value.statements.body[0]])
      emit "}"
      NIL
    end
    def response_out_call(me, n, args, used)
      if n.name == :content_type= && args.size == 1
        t = expr(args[0]).lit
        nope("a kind of answer that is worked out", n) unless t.is_a?(String) && t.match?(%r{\A[a-z]+/[a-z0-9.+-]+\z})
        # Rails keeps the charset the answer has, and gives the default one where the answer had no kind yet.
        cs = ActionDispatch::Response.default_charset&.to_s&.downcase
        nope("a kind of answer where there is no default charset", n) unless cs.is_a?(String) && cs.match?(/\A[\w.-]+\z/)
        emit "cx.rt.content_type_set(#{q(t)}, #{q(cs)})"
        return NIL
      end
      super
    end
    # self.response_body = text: the answer's body is the text, and the answer is done.
    def on_call_node(n, used: true)
      if n.name == :response_body= && n.receiver.is_a?(Prism::SelfNode) && @fn.kind == :controller && n.arguments&.arguments&.size == 1
        v = held(settle(expr(n.arguments.arguments[0])))
        nope("a body that is #{show(v.type)}", n) unless %i[str safe].include?(bare(v.type))
        emit "cx.rt.out.clear()"
        if opt?(v.type)
          x = tmp
          emit "let .Some(#{x}) = #{v.code} else { fail cx.rt.elsewhere(\"a body that is nil\") }"
          emit "cx.rt.raw(#{x})"
        else
          emit "cx.rt.raw(#{v.code})"
        end
        # Only a render says what the answer varies by; a body given by hand, with no render before it, says nothing.
        emit "if !cx.rt.performed { cx.rt.vary = false }"
        emit "cx.rt.performed = true"
        return v
      end
      super
    end
  end
  class Facts
    module Asks
      def self.etag_digest(_app) = ActiveSupport::Digest.hash_digest_class.name
      def self.importmap_digest(_app) = Rails.application.importmap.digest(resolver: ActionController::Base.helpers)
    end
  end
  class Compiler
    prepend RenderedStrings
  end
end
