# frozen_string_literal: true
# Signed global ids and signed messages.
#
# - record.to_sgid (to_signed_global_id, to_sgid_param) with `for:`, `expires_in:` and `expires_at:`: the record's
#   global id in the envelope ActiveSupport::MessageVerifier writes, signed with the key of SignedGlobalID.verifier.
# - GlobalID::Locator.locate_signed(token, for:, only:): the token read, and the record found as the app's locator
#   finds it (Model.find). What may come back is one of the models `only:` names, or any model of the app.
# - Rails.application.message_verifier(:name).generate(value, purpose:, expires_in:, expires_at:) for a value JSON
#   can hold.
#
# That the verifiers write as the compiled code does is proved with samples where the app is built and again at each
# start; the keys are asked for at the start and never kept in a file. Anything read that is signed and yet not as
# expected is Rails' to judge.
module Bor
  module Sgids
    SGID_NAMES = %i[to_sgid to_signed_global_id to_sgid_param].freeze

    def sgid?(t) = t.is_a?(Array) && t[0] == :sgid
    def show(t) = sgid?(t) ? "a signed global id" : super
    def blood(t) = sgid?(t) ? "rt.S" : super
    # Of records of different models: all that is asked of either is its text.
    def join(a, b, at = nil) = sgid?(a) && sgid?(b) && a != b ? [:sgid, nil] : super
    def coerce(v, t, node = nil) = sgid?(t) && sgid?(v.type) ? V.new(v.code, t) : super
    def to_text(v, *more) = sgid?(v.type) ? V.new(v.code, :str) : super

    # How signed global ids are written here, and the place of their key among the facts.
    def sgid_shape(n)
      nope("signed global ids without GlobalID", n) unless defined?(SignedGlobalID) && defined?(GlobalID::Locator)
      shape = Facts::Asks.sgid_shape(nil)
      nope("signed global ids, which are not written as GlobalID writes them by default", n) unless shape.start_with?("plain/")
      facts.same(["sgid_shape"], "how signed global ids are written")
      facts.same(["gid_app"], "the app's name in global ids")
      key = facts.value(["sgid_key"], "the key signed global ids are signed with") or nope("signed global ids", n)
      _, digest, enc, mode, lasts, found = shape.split("/")
      { key:, sha1: digest == "SHA1", enc: enc.to_i, mode: mode.to_i, lasts:, found: found == "1" }
    end
    # What a signed global id is for: "default", or the word given.
    def sgid_purpose(o, n)
      return "default" unless o.key?(:for)
      v = o[:for]
      nope("a signed global id for #{v.type == :nil ? "nothing" : "what is worked out when the program runs"}", n) unless v.lit.is_a?(String) || v.lit.is_a?(Symbol)
      v.lit.to_s
    end
    # A moment a span from now, as `span.from_now` counts it.
    def moment_on(till, n, what)
      till = settle(till)
      case till.type
      when :nil then "Option<i64>.None"
      when :span, :dspan then "Option.Some(cx.rt.now + #{till.code})"
      when :mspan then "Option.Some(rt.months_on(cx.rt.now, #{till.code}))"
      else nope("#{what} that lasts #{show(till.type)}", n) end
    end
    def moment_at(at, n, what)
      at = settle(at)
      case at.type
      when :nil then "Option<i64>.None"
      when :time then "Option.Some(#{at.code})"
      else nope("#{what} until #{show(at.type)}", n) end
    end

    # ActionText::Attachable#attachable_sgid, where it is Action Text's own: to_sgid(expires_in: nil, for: "attachable").to_s.
    def attachable_sgid?(me, n, args)
      return false unless n.name == :attachable_sgid && args.empty? && !n.block && me.type.is_a?(Array) && me.type[0] == :obj && defined?(ActionText::Attachable)
      k = @app.model(me.type[1])
      k < ActionText::Attachable && k.instance_method(:attachable_sgid).owner == ActionText::Attachable
    end
    def typed_call(me, n, args, used)
      if attachable_sgid?(me, n, args)
        sg = expr(Prism.parse("x.to_sgid(expires_in: nil, for: #{ActionText::Attachable::LOCATOR_NAME.to_s.inspect})").value.statements.body[0].copy(receiver: given(held(me), n)))
        return settle(to_text(settle(sg)))
      end
      return super unless SGID_NAMES.include?(n.name) || n.name == :to_gid_param
      me = need(me, n.name) if opt?(me.type) && me.type[1].is_a?(Array) && me.type[1][0] == :obj
      c = me.type.is_a?(Array) && me.type[0] == :obj ? me.type[1] : nil
      return super unless c.is_a?(String) && n.block.nil? && ((d = @app.find_def(c, n.name)).nil? || d == :none || d.file.to_s.start_with?("/"))
      if n.name == :to_gid_param
        return super unless args.empty?
        g = typed_call(me, Hashes::Rewritten.new(n, [], nil, :to_gid), [], true) or return super
        return typed_call(g, Hashes::Rewritten.new(n, [], nil, :to_param), [], true)
      end
      o = args[0] ? expr(args[0]).lit : {}
      nope("#{n.name} with these arguments", n) unless o.is_a?(Hash) && args.size <= 1 && (o.keys - %i[for expires_in expires_at]).empty?
      s = sgid_shape(n)
      purpose = sgid_purpose(o, n)
      till = if o.key?(:expires_at) then moment_at(o[:expires_at], n, "a signed global id")
             elsif o.key?(:expires_in) then moment_on(o[:expires_in], n, "a signed global id")
             else
               case s[:lasts]
               when "none" then "Option<i64>.None"
               when /\As(\d+)\z/ then "Option.Some(cx.rt.now + #{$1.to_i * 1_000_000})"
               when /\Am(\d+)\z/ then "Option.Some(rt.months_on(cx.rt.now, #{$1.to_i}))"
               else nope("a signed global id that lasts as long as the app says, which is not a plain span", n) end
             end
      # GlobalID writes every option but `for:` into the id itself, as parameters after it.
      query = o.reject { |k, _| k == :for }.map do |k, v|
        next k.to_s if v.type == :nil
        nope("a signed global id whose #{k} is worked out when the program runs: GlobalID writes it into the id", n) unless k == :expires_in && v.lit.is_a?(ActiveSupport::Duration)
        URI.encode_www_form(k => v.lit)
      end
      me = held(me)
      g = V.new(me.code, [:gid, c])
      data = settle(V.new(nil, :str, nil, ["\"", gid_head(c, n), gid_id(g), "#{"?#{query.join("&")}" if query.any?}\""]))
      tok = hold("rt.w_token(mut cx.rt, cx.facts.text(#{s[:key]}), #{s[:sha1]}, #{s[:enc]}, #{data.code}, Option.Some(#{text(purpose)}), #{till})?", :str)
      n.name == :to_sgid_param ? tok : V.new(tok.code, [:sgid, c])
    end
    def sgid_call(me, n, args, _used)
      return nil unless args.empty? && n.block.nil?
      case n.name
      when :to_s, :to_param then V.new(me.code, :str)
      when :itself then me
      end
    end

    # The models of the app that have a name, and those of them a signed global id may be found as here.
    def gid_models = ActiveRecord::Base.descendants.select { |m| m.name && !m.abstract_class? }.sort_by(&:name)
    def gid_plain?(m)
      m.descendants.empty? && m.base_class == m && signed_by_id?(m) && m.default_scopes.empty? && @app.columns(m.name).find { _1.name == "id" }&.type == :int
    rescue Blocked, Refused
      raise
    rescue Unsupported
      false
    end
    def only_classes(v, n)
      return [v.type[1]] if v.type.is_a?(Array) && v.type[0] == :class && v.type[1].is_a?(Module)
      if v.parts && v.parts[0] == :list && v.parts[1].all? { _1.type.is_a?(Array) && _1.type[0] == :class && _1.type[1].is_a?(Module) }
        return v.parts[1].map { _1.type[1] }
      end
      nope("locate_signed with an `only:` that is worked out when the program runs", n)
    end

    def class_call(me, n, args, used)
      return super unless defined?(GlobalID::Locator) && me.type[1] == GlobalID::Locator && n.name == :locate_signed
      o = args[1] ? expr(args[1]).lit : {}
      nope("locate_signed with these arguments", n) unless n.block.nil? && args.size.between?(1, 2) && o.is_a?(Hash) && (o.keys - %i[for only]).empty?
      s = sgid_shape(n)
      nope("locate_signed where the app finds global ids in a way of its own", n) unless s[:found]
      purpose = sgid_purpose(o, n)
      only = o.key?(:only) && o[:only].type != :nil ? only_classes(o[:only], n) : nil
      all = gid_models
      allowed = only ? all.select { |m| only.any? { |k| m <= k } } : all
      nope("locate_signed of any of #{allowed.size} models", n) if allowed.size > 64
      given = given_text(expr(args[0]), n, "a signed global id")
      data = hold("rt.w_token_read(mut cx.rt, cx.facts.text(#{s[:key]}), #{s[:sha1]}, true, #{given}, #{text(purpose)}, #{s[:mode]})?", [:opt, :str])
      x, part, id = tmp, tmp, tmp
      # A model whose record cannot be found here (it has kinds, a key of its own, a table elsewhere) is Rails' to find.
      found = allowed.select { gid_plain?(_1) }.filter_map do |m|
        code, v = lines { found_with(m, "x.find(bor_gid)", { bor_gid: V.new(id, :int) }, n) }
        [m, code, v]
      rescue Blocked, Refused
        raise
      rescue Unsupported
        nil
      end
      t = found.map { _3.type }.reject { _1 == :never }.reduce { |a, b| join(a, b) }
      t = t.nil? ? :nil : opt(t)
      r = tmp
      emit "let #{r}: #{blood(t)} = #{zero(t)}" unless t == :nil
      emit "if #{data.code} is .Some(#{x}) {"
      emit "let #{part} = rt.w_gid_read(mut cx.rt, #{x})?"
      emit "let #{id}: i64 = #{part}.1"
      found.each_with_index do |(m, code, v), i|
        emit "#{"else " if i.positive?}if cx.rt.same(#{part}.0, #{text(m.name)}) {"
        @fn.lines.concat(code)
        emit "#{r} = #{coerce(v, t, n).code}" unless v.type == :never
        emit "}"
      end
      # A model the app has and `only:` leaves out is nothing; one found in another way, or no model at all, is Rails'.
      rest = (all - allowed).map { |m| "cx.rt.same(#{part}.0, #{text(m.name)})" }
      emit "#{"else " if found.any?}if #{rest.join(" || ")} {}" if rest.any?
      emit "#{"else " if found.any? || rest.any?}{ fail cx.rt.elsewhere(\"a signed global id of what is found in another way\") }" if found.any? || rest.any?
      emit "if true { fail cx.rt.elsewhere(\"a signed global id of what is found in another way\") }" unless found.any? || rest.any?
      emit "}"
      t == :nil ? NIL : V.new(r, t)
    end

    # Rails.application.message_verifier(:name).generate(value, ...)
    def verifier_call(me, n, args, used)
      return super unless n.name == :generate
      o = args[1] ? expr(args[1]).lit : {}
      nope("generate with these arguments", n) unless n.block.nil? && args.size.between?(1, 2) && o.is_a?(Hash) && (o.keys - %i[purpose expires_in expires_at]).empty?
      name = me.lit.to_s
      shape = Facts::Asks.verifier_shape(nil, name)
      nope("messages of #{name}, which are not written as Rails writes them with JSON", n) unless shape.start_with?("plain/")
      facts.same(["verifier_shape", name], "how messages of #{name} are written")
      key = facts.value(["verifier_hex", name], "the key messages of #{name} are signed with") or nope("messages of #{name}", n)
      _, digest, enc = shape.split("/")
      purpose = if o.key?(:purpose) && o[:purpose].type != :nil
                  nope("a message for what is worked out when the program runs", n) unless o[:purpose].lit.is_a?(String) || o[:purpose].lit.is_a?(Symbol)
                  "Option.Some(#{text(o[:purpose].lit.to_s)})"
                else "Option<rt.S>.None" end
      nope("a message with both expires_in and expires_at", n) if o.key?(:expires_in) && o.key?(:expires_at)
      till = if o.key?(:expires_at) then moment_at(o[:expires_at], n, "a message")
             elsif o.key?(:expires_in) then moment_on(o[:expires_in], n, "a message")
             else "Option<i64>.None" end
      v = real(expr(args[0]))
      ok = ->(t) { %i[str int bool nil sym].include?(bare(t)) || ((arr?(t) || hash?(t)) && t.drop(1).all? { |x| void?(x) || ok.(x) }) || (tup?(t) && t[1].all? { ok.(_1) }) || (any?(t) && kinds_of(t).all? { ok.(_1) }) }
      nope("a message that carries #{show(v.type)}", n) unless ok.(v.type)
      json = typed_call(v, Hashes::Rewritten.new(n, [], nil, :to_json), [], true) || nope("the JSON of #{show(v.type)}", n)
      json = settle(json)
      hold("rt.w_token(mut cx.rt, cx.facts.text(#{key}), #{digest == "SHA1"}, #{enc}, #{json.code}, #{purpose}, #{till})?", :str)
    end
  end
  class Compiler
    prepend Sgids
  end
  module Facts::Asks
    module_function
    SAMPLE_AT = Time.utc(2030, 1, 2, 3, 4, 5, 678_999)
    # The three ways base64 is written: the usual letters filled with "=", the URL's letters, and those filled.
    def b64(enc, s) = enc == 0 ? Base64.strict_encode64(s) : Base64.urlsafe_encode64(s, padding: enc == 2)
    def gid_app(_app) = GlobalID.app.to_s
    # "plain/DIGEST/ENC/N/LASTS/FOUND" when a sample signed global id is, byte for byte, what the compiled code writes:
    # ENC as in b64, N as in signed_shape, LASTS how long one lasts when nothing is said (none, sSECONDS, mMONTHS, or
    # odd), FOUND 1 when records are found by the locator GlobalID comes with.
    def sgid_shape(_app)
      v = SignedGlobalID.verifier
      return "other" unless v.instance_of?(GlobalID::Verifier) || v.instance_of?(ActiveSupport::MessageVerifier)
      secret, digest = v.instance_variable_get(:@secret), v.instance_variable_get(:@digest).to_s.upcase
      return "other" unless secret.is_a?(String) && %w[SHA1 SHA256].include?(digest)
      sign = ->(enc, e) { b = b64(enc, e); "#{b}--#{OpenSSL::HMAC.hexdigest(digest, secret, b)}" }
      samples = [
        ['{"_rails":{"data":"gid://probe/Probe/1","pur":"default"}}', v.generate("gid://probe/Probe/1", purpose: "default")],
        ['{"_rails":{"data":"gid://probe/Probe/12","pur":"default"}}', v.generate("gid://probe/Probe/12", purpose: "default")],
        # In these is every sign in which one base64 differs from another, at each place it can have.
        *["", "x", "xy"].map { |lead| ["{\"_rails\":{\"data\":\"gid://probe/#{lead}?~?~?~\",\"pur\":\"default\"}}", v.generate("gid://probe/#{lead}?~?~?~", purpose: "default")] },
        ['{"_rails":{"data":"gid://probe/Probe/123","exp":"2030-01-02T03:04:05.678Z","pur":"a b"}}', v.generate("gid://probe/Probe/123", purpose: "a b", expires_at: SAMPLE_AT)]
      ]
      enc = [0, 1, 2].find { |e| samples.all? { |env, real| sign.(e, env) == real } } or return "other"
      behind = v.instance_variable_get(:@rotations).to_a
      apart = behind.all? { _1.instance_variable_get(:@secret) != secret || _1.instance_variable_get(:@digest).to_s.upcase != digest }
      d = SignedGlobalID.expires_in
      parts = d.respond_to?(:parts) ? d.parts : nil
      utc = Time.zone.nil? || Time.zone.utc_offset.zero? && Time.zone.tzinfo.current_period.std_offset.zero? && %w[UTC Etc/UTC].include?(Time.zone.tzinfo.name)
      lasts = if d.nil? then "none"
              elsif parts && (parts.keys - %i[seconds minutes hours]).empty? && parts.values.all?(Integer) then "s#{d.to_i}"
              elsif parts && (parts.keys - %i[months years]).empty? && parts.values.all?(Integer) && utc then "m#{parts.fetch(:years, 0) * 12 + parts.fetch(:months, 0)}"
              else "odd" end
      found = GlobalID::Locator.instance_variable_get(:@locators).to_h.empty? && GlobalID::Locator.default_locator.instance_of?(GlobalID::Locator::UnscopedLocator)
      "plain/#{digest}/#{enc}/#{behind.empty? ? 0 : apart ? 1 : 2}/#{lasts}/#{found ? 1 : 0}"
    rescue StandardError
      "other"
    end
    def sgid_key(_app) = SignedGlobalID.verifier.instance_variable_get(:@secret).unpack1("H*")
    # "plain/DIGEST/ENC" when samples of the app's named verifier are, byte for byte, what the compiled code writes:
    # with nothing said the value alone, and else the envelope with what it is for and until when.
    def verifier_shape(_app, name)
      v = Rails.application.message_verifier(name)
      return "other" unless v.instance_of?(ActiveSupport::MessageVerifier)
      secret, digest = v.instance_variable_get(:@secret), v.instance_variable_get(:@digest).to_s.upcase
      return "other" unless secret.is_a?(String) && %w[SHA1 SHA256].include?(digest)
      sign = ->(enc, e) { b = b64(enc, e); "#{b}--#{OpenSSL::HMAC.hexdigest(digest, secret, b)}" }
      samples = [
        ['{"a":1,"b":"x"}', v.generate({ "a" => 1, "b" => "x" })],
        ['[7,"y",null]', v.generate([7, "y", nil])],
        *["", "x", "xy"].map { |lead| ["\"#{lead}?~?~?~\"", v.generate("#{lead}?~?~?~")] },
        ['{"_rails":{"data":[7,"y",null],"pur":"p"}}', v.generate([7, "y", nil], purpose: "p")],
        ['{"_rails":{"data":"s","exp":"2030-01-02T03:04:05.678Z"}}', v.generate("s", expires_at: SAMPLE_AT)],
        ['{"_rails":{"data":{"a":true},"exp":"2030-01-02T03:04:05.678Z","pur":"p q"}}', v.generate({ "a" => true }, expires_at: SAMPLE_AT, purpose: "p q")]
      ]
      enc = [0, 1].find { |e| samples.all? { |env, real| sign.(e, env) == real } } or return "other"
      "plain/#{digest}/#{enc}"
    rescue StandardError
      "other"
    end
    def verifier_hex(_app, name) = Rails.application.message_verifier(name).instance_variable_get(:@secret).unpack1("H*")
  end
end
