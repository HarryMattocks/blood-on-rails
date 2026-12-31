# frozen_string_literal: true
# has_secure_password: authenticate, authenticate_by, password= with its validations, and the password reset token.
# The hashing is bcrypt's own C (Openwall's crypt_blowfish), taken from the bcrypt gem the app bundles where the app
# is built and compiled into the program: the code Ruby runs, with nothing more to install. Tokens are written as
# ActiveSupport::MessageVerifier writes them, which is proved with a sample at the build and at each start.
module Bor
  module Secure
    SECURE_FILE = "active_model/secure_password.rb"
    # The gem's C beside crypt.c, which then has bcrypt in it.
    def self.sources(dir)
      src = Gem.loaded_specs["bcrypt"]&.full_gem_path&.then { "#{_1}/ext/mri" }
      return unless src && File.exist?("#{src}/crypt_blowfish.c") && File.exist?("#{src}/crypt_blowfish.h")
      FileUtils.cp(["#{src}/crypt_blowfish.c", "#{src}/crypt_blowfish.h"], dir)
      File.write("#{dir}/crypt.c", "#define BOR_HAS_BCRYPT 1\n" + File.read("#{dir}/crypt.c"))
      File.write("#{dir}/package.blood", File.read("#{dir}/package.blood").sub('"crypt.c"', '"crypt.c", "crypt_blowfish.c"'))
    end
    def bcrypt!(n)
      nope("bcrypt, which the app does not bundle as the gem with its C", n) unless Gem.loaded_specs["bcrypt"] && File.exist?("#{Gem.loaded_specs["bcrypt"].full_gem_path}/ext/mri/crypt_blowfish.c")
    end
    # The attributes has_secure_password made, where the app has not written the methods anew.
    def secure_attrs(c)
      (@secure ||= {})[c] ||= begin
        m = @app.model(c)
        @app.columns(c).map(&:name).select { _1.end_with?("_digest") }.map { _1.delete_suffix("_digest") }.select do |a|
          m.method_defined?(:"authenticate_#{a}") && m.instance_method(:"authenticate_#{a}").owner.is_a?(ActiveModel::SecurePassword::InstanceMethodsOnActivation) &&
            [:"#{a}=", :"authenticate_#{a}", :"#{a}_digest=", :"#{a}_digest", :"#{a}_salt"].none? { |x| @app.find_def(c, x) }
        end
      end
    end
    def virtuals(c) = (super + secure_attrs(c).flat_map { [_1, "#{_1}_confirmation", "#{_1}_challenge"] }).uniq
    def password_cost(n = nil) = facts.value(["password_cost"], "the cost of a password's hash") || nope("the cost of a password's hash", n)
    # password = x: nil takes the digest away, an empty text changes nothing, anything else is remembered and hashed.
    def virtual_set(me, name, code)
      c = me.type[1]
      return super unless secure_attrs(c).include?(name)
      bcrypt!(nil)
      k = cols(c).find { _1.name == "#{name}_digest" }
      t = tmp
      set = ->(v) { "#{model_fn(c, :set, k.name)}(mut cx, #{me.code}, #{v})#{set_fails(c, k)}" }
      emit "let #{t}: Option<rt.S> = #{code}"
      emit "if #{t} is .Some(p#{t}) {"
      emit "if p#{t}.len() > 0 {"
      emit "#{row(me)}.x_#{name} = #{t}"
      emit "let d#{t}: rt.S = rt.w_bcrypt_new(mut cx.rt, p#{t}, cx.facts.int(#{password_cost}))?"
      emit set.("Option.Some(d#{t})")
      emit "}"
      emit "} else {"
      emit "#{row(me)}.x_#{name} = .None"
      emit set.("Option<rt.S>.None")
      emit "}"
    end
    # The three checks has_secure_password adds before the confirmation: a digest, the challenge, the length.
    def validation(c, k, me)
      f = k.filter
      return super unless f.is_a?(Proc) && f.source_location[0].end_with?(SECURE_FILE)
      attr = f.binding.local_variable_get(:attribute).to_s
      at = @app.model(c)._validate_callbacks.map(&:filter).select { _1.is_a?(Proc) && _1.source_location[0].end_with?(SECURE_FILE) && _1.binding.local_variable_get(:attribute).to_s == attr }.map { _1.source_location[1] }.uniq.sort
      raise Unsupported.new("has_secure_password with other checks than Rails 8.1 has", c) unless at.size == 3 && secure_attrs(c).include?(attr)
      conds, on = conditions_of(k, c)
      under(c, conds, on, "ctx", me) do
        a = row(me)
        case at.index(f.source_location[1])
        when 0
          emit "if #{blank(V.new("#{a}.c_#{attr}_digest", [:opt, :str]))} {"
          fail_with(me, attr, :blank)
          emit "}"
        when 1
          bcrypt!(nil)
          ch, ok = tmp, tmp
          emit "if #{a}.x_#{attr}_challenge is .Some(#{ch}) {"
          was = settle(obj_call(me, call_named("#{attr}_digest_was"), [], true) || raise(Unsupported.new("the digest as it was", c)))
          emit "let #{ok}: bool = false"
          emit "if #{coerce(was, [:opt, :str]).code} is .Some(w#{ok}) { if !#{blank(V.new("w#{ok}", :str))} { #{ok} = rt.w_bcrypt_is(mut cx.rt, w#{ok}, #{ch})? } }"
          emit "if !#{ok} {"
          fail_with(me, "#{attr}_challenge", :invalid)
          emit "}"
          emit "}"
        when 2
          pw = tmp
          emit "if #{a}.x_#{attr} is .Some(#{pw}) { if !#{blank(V.new(pw, :str))} && #{pw}.len() > 72 {"
          fail_with(me, attr, :password_too_long)
          emit "} }"
        end
      end
    end
    # digest.present? && BCrypt::Password.new(digest).is_password?(given), as true or false
    def secure_is(me, attr, pw)
      ok = tmp
      emit "let #{ok}: bool = false"
      emit "if #{row(me)}.c_#{attr}_digest is .Some(d#{ok}) { if !#{blank(V.new("d#{ok}", :str))} { #{ok} = rt.w_bcrypt_is(mut cx.rt, d#{ok}, #{pw})? } }"
      ok
    end
    def given_text(v, n, what)
      v = settle(v)
      case v.type
      when :str, :safe then "Option.Some(#{v.code})"
      when [:opt, :str] then v.code
      when :nil then "Option<rt.S>.None"
      else nope("#{what} given #{show(v.type)}", n)
      end
    end
    def obj_call(me, n, args, used)
      c = me.type[1]
      return super unless c.is_a?(String) && secure_attrs(c).any?
      name = n.name.to_s
      attr = name == "authenticate" ? "password" : name.delete_prefix("authenticate_")
      if (name == "authenticate" || name.start_with?("authenticate_")) && secure_attrs(c).include?(attr) && args.size == 1 && n.block.nil?
        bcrypt!(n)
        me = held(me)
        pw = hold("(#{given_text(expr(args[0]), n, name)} ?? #{text("")})", :str)
        ok = secure_is(me, attr, pw.code)
        return hold("(if #{ok} { Option<u32>.Some(#{me.code}) } else { .None })", [:destroyed, c])
      end
      attr = name.delete_suffix("_reset_token")
      if name.end_with?("_reset_token") && secure_attrs(c).include?(attr) && args.empty? && !@app.find_def(c, n.name)
        me = held(me)
        d = reset_token(c, attr, n)
        id = hold("(#{row(me)}.c_id ?? fail cx.rt.elsewhere(\"a token for a record not yet saved\"))", :int)
        data = hold("rt.w_reset_data(mut cx.rt, #{id.code}, #{row(me)}.c_#{attr}_digest)?", :str)
        till = d[:lasts] ? "Option.Some(cx.rt.now + #{d[:lasts] * 1_000_000})" : "Option<i64>.None"
        return hold("rt.w_token(mut cx.rt, cx.facts.text(#{d[:key]}), #{d[:sha1]}, #{d[:url] ? 1 : 0}, #{data.code}, Option.Some(#{text(d[:purpose])}), #{till})?", :str)
      end
      super
    end
    # How the model's reset tokens are written, proved against Rails' own, and the place of the key among the facts.
    def reset_token(c, attr, n)
      k = @app.model(c)
      defn = k.respond_to?(:token_definitions) && k.token_definitions[:"#{attr}_reset"]
      nope("#{attr}_reset_token of #{c}, which is not has_secure_password's own", n) unless defn && defn.block&.source_location&.first.to_s.end_with?(SECURE_FILE) && signed_by_id?(k)
      shape = Facts::Asks.token_shape(nil, k.name)
      nope("tokens of #{c}, which are not written as Rails writes them by default", n) unless shape.start_with?("plain/")
      facts.same(["token_shape", k.name], "how #{c} writes its tokens")
      key = facts.value(["token_key", k.name], "the key #{c} signs its tokens with") or nope("tokens of #{c}", n)
      _, sha, url, mode = shape.split("/")
      { key:, sha1: sha == "SHA1", url: url == "1", mode: mode.to_i, purpose: defn.full_purpose, lasts: defn.expires_in&.to_i }
    end
    # Model.find_by(...) with values the compiler holds: {name => V}
    def found_with(k, call, binds, n)
      was = binds.keys.to_h { [_1, @fn.vars[_1]] }
      binds.each { |name, v| @fn.vars[name] = v }
      node = Prism.parse(call).value.statements.body[0]
      settle(typed_call(V.new(nil, [:class, k]), node, node.arguments.arguments, true) || nope("#{call[/\.(\w+)/, 1]} of #{k.name}", n))
    ensure
      was.each { |name, v| v ? @fn.vars[name] = v : @fn.vars.delete(name) }
    end
    def class_call(me, n, args, used)
      k = me.type[1]
      return super unless k.is_a?(Class) && k < ActiveRecord::Base && App.name_of(k) && !k.abstract_class? && n.block.nil? && secure_attrs(App.name_of(k)).any? && !@app.find_def(k, n.name, singleton: true)
      return authenticate_by(k, n, args) if n.name == :authenticate_by && args.size == 1
      name = n.name.to_s
      if args.size == 1 && (m = name.match(/\Afind_by_(\w+)_reset_token(!?)\z/)) && secure_attrs(k.name).include?(m[1])
        return by_reset_token(k, m[1], m[2] == "!", args[0], n)
      end
      if args.size == 2 && %w[find_by_token_for find_by_token_for!].include?(name) && (p = expr(args[0]).lit.to_s).end_with?("_reset") && secure_attrs(k.name).include?(p.delete_suffix("_reset"))
        return by_reset_token(k, p.delete_suffix("_reset"), name.end_with?("!"), args[1], n)
      end
      super
    end
    # find_by_password_reset_token: the token read, the record found by the id in it, and the record's own salt
    # compared with the one in the token (a password changed since makes the token worthless).
    def by_reset_token(k, attr, bang, arg, n)
      c = k.name
      d = reset_token(c, attr, n)
      data = hold("rt.w_token_read(mut cx.rt, cx.facts.text(#{d[:key]}), #{d[:sha1]}, false, #{given_text(expr(arg), n, "a token")}, #{text(d[:purpose])}, #{d[:mode]})?", [:opt, :str])
      x, id = tmp, tmp
      code, v = lines do
        emit "let #{id}: i64 = cx.rt.json_int((cx.rt.json_at(#{x}, 0)? ?? fail cx.rt.elsewhere(\"a token with no id\")))?"
        rec = found_with(k, bang ? "x.find(bor_id)" : "x.find_by(id: bor_id)", { bor_id: V.new(id, :int) }, n)
        rec = coerce(rec, opt?(rec.type) ? rec.type : opt(rec.type), n)
        u, r = tmp, tmp
        emit "let #{r}: #{blood(rec.type)} = .None"
        emit "if #{rec.code} is .Some(#{u}) {"
        mine = V.new(u, bare(rec.type))
        emit "if rt.w_reset_same(mut cx.rt, #{x}, #{id}, #{row(mine)}.c_#{attr}_digest)? { #{r} = #{rec.code} }"
        emit "}"
        V.new(r, rec.type)
      end
      out = tmp
      emit "let #{out}: #{blood(v.type)} = .None"
      emit "if #{data.code} is .Some(#{x}) {"
      @fn.lines.concat(code)
      emit "#{out} = #{v.code}"
      emit "}"
      return V.new(out, v.type) unless bang
      # With `!` a token that does not hold is ActiveSupport::MessageVerifier::InvalidSignature, which the app may rescue.
      got = tmp
      emit "let .Some(#{got}) = #{out} else {"
      emit "cx.rt.app_err = #{error_id(ActiveSupport::MessageVerifier::InvalidSignature)}"
      emit "fail cx.rt.raise(.Error, \"ActiveSupport::MessageVerifier::InvalidSignature\")"
      emit "}"
      V.new(got, bare(v.type))
    end
    # User.authenticate_by(email_address: e, password: p): found by what is no password, and then every password
    # checked. For nobody found a hash is made all the same and thrown away, as Rails does, so that the time taken
    # does not say whether there is such a user.
    def authenticate_by(k, n, args)
      c = k.name
      bcrypt!(n)
      nope("authenticate_by of #{c}, which runs code of its own when a record is made", n) if app_callbacks(c, :initialize).any? || app_callbacks(c, :find).any?
      arg = args[0]
      pairs =
        if arg.is_a?(Prism::KeywordHashNode) || arg.is_a?(Prism::HashNode)
          nope("authenticate_by with these arguments", n) unless arg.elements.all? { _1.is_a?(Prism::AssocNode) && _1.key.is_a?(Prism::SymbolNode) }
          arg.elements.map { |e| [e.key.unescaped, given_text(expr(e.value), n, e.key.unescaped)] }
        else
          v = settle(expr(arg))
          nope("authenticate_by of #{show(v.type)}", n) unless v.type.is_a?(Array) && v.type[0] == :attrs && v.type[1].all?(String)
          v = held(v)
          v.type[1].map do |name|
            # A name the request did not send is not in the hash at all: fewer names, or Rails' ArgumentError.
            emit "if cx.rt.param(#{v.code}, #{text(name)}) == 0 { fail cx.rt.elsewhere(\"authenticate_by without #{name}\") }"
            [name, hold("rt.w_scalar(mut cx.rt, #{v.code}, #{text(name)})?", [:opt, :str]).code]
          end
        end
      names = @app.columns(c).map(&:name)
      pws, ids = pairs.partition { |name, _| !names.include?(name) && names.include?("#{name}_digest") }
      nope("authenticate_by without a password or without anything to find by", n) if pws.empty? || ids.empty?
      nope("authenticate_by of #{c} by #{(pws.map(&:first) - secure_attrs(c)).join(", ")}", n) unless (pws.map(&:first) - secure_attrs(c)).empty?
      nope("authenticate_by of #{c} by #{(ids.map(&:first) - names).join(", ")}", n) unless (ids.map(&:first) - names).empty?
      t = opt?((probe = lines { found_with(k, "x.find_by(#{ids.map { |name, _| "#{name}: bor_#{name}" }.join(", ")})", ids.to_h { |name, _| [:"bor_#{name}", V.new("x", :str)] }, n) }[1]).type) ? probe.type : opt(probe.type)
      out, go = tmp, tmp
      emit "let #{out}: #{blood(t)} = .None"
      emit "let #{go}: bool = true"
      held_pw = pws.map do |name, code|
        p = tmp
        emit "let #{p}: rt.S = #{code} ?? #{text("")}"
        emit "if #{p}.len() == 0 { #{go} = false }"
        [name, p]
      end
      emit "if #{go} {"
      binds = ids.to_h do |name, code|
        x = tmp
        emit "let #{x}: rt.S = #{code} ?? fail cx.rt.elsewhere(\"authenticate_by with nothing for #{name}\")"
        [:"bor_#{name}", V.new(x, :str)]
      end
      rec = found_with(k, "x.find_by(#{ids.map { |name, _| "#{name}: bor_#{name}" }.join(", ")})", binds, n)
      rec = coerce(rec, t, n)
      u, ok = tmp, tmp
      emit "if #{rec.code} is .Some(#{u}) {"
      emit "let #{ok}: bool = true"
      held_pw.each { |name, p| emit "if !#{secure_is(V.new(u, bare(t)), name, p)} { #{ok} = false }" }
      emit "if #{ok} { #{out} = #{rec.code} }"
      emit "} else {"
      held_pw.each { |_, p| emit "let _ = rt.w_bcrypt_new(mut cx.rt, #{p}, cx.facts.int(#{password_cost(n)}))?" }
      emit "}"
      emit "}"
      V.new(out, t)
    end
  end
  class Compiler
    prepend Secure
  end
  module Facts::Asks
    module_function
    # BCrypt::Password.create's cost as has_secure_password asks for it.
    def password_cost(_app) = ActiveModel::SecurePassword.min_cost ? BCrypt::Engine::MIN_COST : BCrypt::Engine.cost
    # "plain/SHA1|SHA256/1|0/N": the digest, whether the URL's letters are used, and N as in signed_shape; "other"
    # when a sample token is not, byte for byte, what the compiled code writes.
    def token_shape(_app, name)
      v = Object.const_get(name).generated_token_verifier
      return "other" unless v.instance_of?(ActiveSupport::MessageVerifier)
      secret, digest = v.instance_variable_get(:@secret), v.instance_variable_get(:@digest).to_s.upcase
      return "other" unless secret.is_a?(String) && %w[SHA1 SHA256].include?(digest)
      env = '{"_rails":{"data":[12345,"abcdefghij"],"exp":"2030-01-02T03:04:05.678Z","pur":"Probe\\npassword_reset\\n900"}}'
      real = v.generate([12_345, "abcdefghij"], purpose: "Probe\npassword_reset\n900", expires_at: Time.utc(2030, 1, 2, 3, 4, 5, 678_999))
      # Two samples of lengths that the two ways of writing base64 end differently.
      url = v.instance_variable_get(:@url_safe) ? true : false
      sign = ->(e) { b = url ? Base64.urlsafe_encode64(e, padding: false) : Base64.strict_encode64(e); "#{b}--#{OpenSSL::HMAC.hexdigest(digest, secret, b)}" }
      return "other" unless sign.(env) == real && sign.('{"_rails":{"data":[7,null],"pur":"Probe"}}') == v.generate([7, nil], purpose: "Probe") &&
                            sign.('{"_rails":{"data":[77,null],"pur":"Probe"}}') == v.generate([77, nil], purpose: "Probe")
      behind = v.instance_variable_get(:@rotations).to_a
      apart = behind.all? { _1.instance_variable_get(:@secret) != secret || _1.instance_variable_get(:@digest).to_s.upcase != digest }
      "plain/#{digest}/#{url ? 1 : 0}/#{behind.empty? ? 0 : apart ? 1 : 2}"
    rescue StandardError
      "other"
    end
    def token_key(_app, name) = Object.const_get(name).generated_token_verifier.instance_variable_get(:@secret).unpack1("H*")
  end
end
