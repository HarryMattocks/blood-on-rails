# frozen_string_literal: true
# Signed ids: record.signed_id and Model.find_signed, as ActiveSupport::MessageVerifier writes and reads them with
# JSON, SHA256 and the URL's own letters. That the app's verifier is of that kind is proved where the app is built
# and again at each start: a sample id written here must be, byte for byte, the one Rails writes. The key is asked
# for at the start and never kept in a file. What only another verifier of the app could read (one it rotated away
# from) is Rails' to judge.
module Bor
  module Signed
    # The place of the key among the facts, and how much of a refusal compiled code may give by itself.
    def signer(k, n)
      k = Object.const_get(k) if k.is_a?(String)
      shape = Facts::Asks.signed_shape(nil, k.name)
      nope("signed ids of #{k.name}, which are not written as Rails writes them by default", n) unless shape.start_with?("plain/")
      nope("signed ids of #{k.name}, whose key is not a whole number", n) unless signed_by_id?(k) && @app.columns(k.name).find { _1.name == "id" }&.type == :int
      facts.same(["signed_shape", k.name], "how #{k.name} signs its ids")
      key = facts.value(["signed_key", k.name], "the key #{k.name} signs its ids with") or nope("signed ids of #{k.name}", n)
      [shape.delete_prefix("plain/").to_i, key]
    end
    # The key is the usual `id`: asked without the database, which may not be there where the app is built.
    def signed_by_id?(k)
      pk = k.instance_variable_get(:@primary_key)
      !(Symbol === pk) && !(Array === pk) && (!(String === pk) || pk == "id")
    end
    # [the model's own word, the app's after it].compact_blank.join("/")
    def signed_purpose(k, v, n)
      k = Object.const_get(k) if k.is_a?(String)
      base = k.base_class.name.underscore
      return text(base) if v.nil? || v.type == :nil
      nope("a purpose that is #{show(v.type)}", n) unless v.lit.is_a?(String) || v.lit.is_a?(Symbol)
      text([base, v.lit.to_s].reject(&:blank?).join("/"))
    end
    def obj_call(me, n, args, used)
      c = me.type[1]
      return super unless n.name == :signed_id && n.block.nil? && c.is_a?(String) && !@app.find_def(c, :signed_id)
      o = args[0] ? expr(args[0]).lit : {}
      nope("signed_id with these arguments", n) unless o.is_a?(Hash) && args.size <= 1 && (o.keys - %i[purpose expires_in expires_at]).empty?
      nope("signed_id until a moment", n) if o[:expires_at] && o[:expires_at].type != :nil
      _, key = signer(c, n)
      me = held(me)
      id = hold("(#{row(me)}.c_id ?? fail cx.rt.elsewhere(\"a signed id of a record not yet saved\"))", :int)
      till = settle(o[:expires_in]) if o[:expires_in]
      # A lifetime in whole days ends that many calendar days on, in the app's zone: the same as so many times
      # 24 hours only where that zone never moves its clock.
      days = till && till.type == :dspan
      nope("signed_id that lasts a number of days, in a zone that moves its clock", n) if days && !steady_zone?
      nope("signed_id that lasts #{show(till.type)}", n) if till && !%i[span dspan nil].include?(till.type)
      till = till && %i[span dspan].include?(till.type) ? "Option.Some(cx.rt.now + #{till.code})" : "Option<i64>.None"
      hold("rt.w_signed_id(mut cx.rt, cx.facts.text(#{key}), #{id.code}, #{signed_purpose(c, o[:purpose], n)}, #{till})?", :str)
    end
    # Whether the app's zone keeps one offset for good (UTC does; a zone with summer time does not).
    def steady_zone?
      tz = Time.zone.tzinfo
      tz.transitions_up_to(Time.utc(2100), Time.utc(2000)).empty?
    rescue StandardError
      false
    end
    # In a method of the model itself: find_signed(token, purpose:).
    def free_call(n, args, used)
      k = @fn.mod
      return super unless %i[find_signed find_signed!].include?(n.name) && n.receiver.nil? && %i[module relation].include?(@fn.kind) && k.is_a?(Class) && k < ActiveRecord::Base && !@app.find_def(k, n.name, singleton: true)
      # Asked of a query (Model.recent.by_token), it looks among what that query finds.
      was, @signed_in = @signed_in, (@fn.me if @fn.kind == :relation && @fn.me&.type == [:rel, k.name])
      class_call(V.new(nil, [:class, k]), n, args, used)
    ensure
      @signed_in = was if %i[find_signed find_signed!].include?(n.name)
    end
    def class_call(me, n, args, used)
      k = me.type[1]
      return super unless %i[find_signed find_signed!].include?(n.name) && k.is_a?(Class) && k < ActiveRecord::Base && !@app.find_def(k, n.name, singleton: true)
      o = args[1] ? expr(args[1]).lit : {}
      nope("#{n.name} with these arguments", n) unless n.block.nil? && args.size.between?(1, 2) && o.is_a?(Hash) && (o.keys - %i[purpose]).empty?
      mode, key = signer(k, n)
      bang = n.name == :find_signed!
      s = settle(expr(args[0]))
      given = case s.type
              when :str, :safe then "Option.Some(#{s.code})"
              when [:opt, :str] then s.code
              when :nil then "Option<rt.S>.None"
              else nope("#{n.name} of #{show(s.type)}", n)
              end
      # With `!` a refusal is an error of Rails' own: Rails raises it.
      id = hold("rt.w_signed_read(mut cx.rt, cx.facts.text(#{key}), #{given}, #{signed_purpose(k, o[:purpose], n)}, #{bang ? 3 : mode})?", [:opt, :int])
      x = tmp
      was = @fn.vars[:bor_signed]
      @fn.vars[:bor_signed] = V.new(x, :int)
      node = Prism.parse(bang ? "x.find(bor_signed)" : "x.find_by(id: bor_signed)").value.statements.body[0]
      code, v = lines { settle(typed_call(@signed_in || me, node, node.arguments.arguments, true) || nope("#{n.name} of #{k.name}", n)) }
      was ? @fn.vars[:bor_signed] = was : @fn.vars.delete(:bor_signed)
      if bang
        emit "let .Some(#{x}) = #{id.code} else { fail cx.rt.elsewhere(\"a signed id that Rails refuses\") }"
        @fn.lines.concat(code)
        return v
      end
      r = tmp
      t = opt?(v.type) ? v.type : opt(v.type)
      emit "let #{r}: #{blood(t)} = .None"
      emit "if #{id.code} is .Some(#{x}) {"
      @fn.lines.concat(code)
      emit "#{r} = #{coerce(v, t, n).code}"
      emit "}"
      V.new(r, t)
    end
  end
  class Compiler
    prepend Signed
  end
  module Facts::Asks
    module_function
    # "plain/N" when the model's verifier writes ids as the compiled code does: N is 0 with no other verifier behind
    # it, 1 when those behind it have another key or digest (so what this one signed is this one's alone), 2 otherwise.
    def signed_shape(_app, name)
      v = Object.const_get(name).signed_id_verifier
      return "other" unless v.instance_of?(ActiveSupport::MessageVerifier)
      secret = v.instance_variable_get(:@secret)
      return "other" unless secret.is_a?(String) && v.instance_variable_get(:@url_safe) && v.instance_variable_get(:@digest).to_s.upcase == "SHA256"
      sign = ->(env) { b = Base64.urlsafe_encode64(env, padding: false); "#{b}--#{OpenSSL::HMAC.hexdigest("SHA256", secret, b)}" }
      same = v.generate(12_345, purpose: "probe/x") == sign.('{"_rails":{"data":12345,"pur":"probe/x"}}') &&
             v.generate(-7, purpose: "probe", expires_at: Time.utc(2030, 1, 2, 3, 4, 5, 678_999)) == sign.('{"_rails":{"data":-7,"exp":"2030-01-02T03:04:05.678Z","pur":"probe"}}')
      return "other" unless same
      behind = v.instance_variable_get(:@rotations).to_a
      apart = behind.all? { _1.instance_variable_get(:@secret) != secret || _1.instance_variable_get(:@digest).to_s != v.instance_variable_get(:@digest).to_s }
      "plain/#{behind.empty? ? 0 : apart ? 1 : 2}"
    rescue StandardError
      "other"
    end
    def signed_key(_app, name) = Object.const_get(name).signed_id_verifier.instance_variable_get(:@secret).unpack1("H*")
    # A key the app's own generator makes of its secret for a salt (settings.rb), in hex.
    def derived_key(_app, salt, size) = Rails.application.key_generator.generate_key(salt, size.to_i).unpack1("H*")
  end
end
