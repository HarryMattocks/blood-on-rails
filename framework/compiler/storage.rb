# frozen_string_literal: true
# Attached files (Active Storage), read: whether there is one, what kind it is, a variant of it, and the address of
# the file or the variant. Nothing is done to a picture here: an address is a text, made as Rails makes it, with the
# file's signed id and the variant's key signed by ActiveStorage.verifier. That the verifier writes as this code does
# is proved with samples where the app is built and at each start; the key is asked for at the start.
#
#   record.photo.variable?, .content_type, .byte_size      nil where no file is attached
#   record.photo.variant(:thumb), .variant(resize_to_limit: [100, 100])
#   url_for(x), polymorphic_path(x), rails_blob_path(x), rails_representation_url(x),
#   rails_storage_proxy_path(x), rails_storage_redirect_url(x)       x a file or a variant
#
# A variant asked of a file that cannot have one, an address of a file that is not there, and anything else asked of
# a file are Rails'.
module Bor
  module Storage
    STORAGE_ASKS = %i[variable? variant content_type byte_size].freeze
    STORAGE_LINKS = { url_for: [nil, nil], polymorphic_path: [nil, false], polymorphic_url: [nil, true],
                      rails_blob_path: [nil, false], rails_blob_url: [nil, true], rails_representation_path: [nil, false], rails_representation_url: [nil, true],
                      rails_storage_proxy_path: ["proxy", false], rails_storage_proxy_url: ["proxy", true],
                      rails_storage_redirect_path: ["redirect", false], rails_storage_redirect_url: ["redirect", true] }.freeze

    def show(t) = t == :variant ? "a variant of a file" : t == :attached_blob ? "the blob of a file" : super
    # A picture may be a variant of a file, an address written out, or nothing.
    def unitable?(t) = t == :variant || super
    def ruby_kind(t) = t == :variant && defined?(ActiveStorage::VariantWithRecord) ? [ActiveStorage.track_variants ? ActiveStorage::VariantWithRecord : ActiveStorage::Variant] : super

    # How files are addressed here, and the place of the key among the facts.
    def storage(n)
      nope("attached files without Active Storage", n) unless defined?(ActiveStorage::Blob)
      shape = Facts::Asks.storage_shape(nil)
      nope("attached files, whose addresses are not signed as Rails signs them by default", n) unless shape.start_with?("plain/")
      facts.same(["storage_shape"], "how attached files are addressed")
      facts.same(["storage_kinds"], "which files are pictures")
      key = facts.value(["storage_key"], "the key the addresses of files are signed with") or nope("attached files", n)
      _, digest, enc, lasts, route = shape.split("/")
      till = lasts == "none" ? "Option<i64>.None" : "Option.Some(cx.rt.now + #{lasts.to_i * 1_000_000})"
      { key:, sha1: digest == "SHA1", enc: enc.to_i, till:, route: }
    end
    def storage_pool = (@pools["t_as_variant"] = "(rt.S, rt.S, rt.S)"; "cx.t_as_variant")

    # The file attached to a record under a name: whether there is one, its number, its name and its kind.
    def blob_of(me, n)
      owner, name = me.lit
      nope("a file of a record that may be nil", n) if opt?(owner.type)
      c = owner.type[1]
      sql = "SELECT b.\"id\", b.\"filename\", b.\"content_type\", b.\"byte_size\" FROM \"active_storage_blobs\" b INNER JOIN \"active_storage_attachments\" a ON a.\"blob_id\" = b.\"id\" " \
            "WHERE a.\"record_id\" = ? AND a.\"record_type\" = '#{@app.model(c).polymorphic_name}' AND a.\"name\" = '#{name}' LIMIT 1"
      st, there, id, file, kind, size = tmp, tmp, tmp, tmp, tmp, tmp
      emit "let #{st}: u64 = cx.rt.sql(#{text(sql)})?"
      emit "cx.rt.bind(#{st}, 1, rt.int_bind(#{rec(owner)}.c_id))"
      emit "let #{there}: bool = #{rec(owner)}.c_id.is_some() && cx.rt.step(#{st})?"
      emit "let #{id}: i64 = 0"
      emit "let #{file}: rt.S = rt.S { v: 0 }"
      emit "let #{kind}: Option<rt.S> = .None"
      emit "let #{size}: Option<i64> = .None"
      emit "if #{there} { #{id} = cx.rt.col_int(#{st}, 0) ?? 0\n#{file} = cx.rt.col_str(#{st}, 1) ?? rt.S { v: 0 }\n#{kind} = cx.rt.col_str(#{st}, 2)\n#{size} = cx.rt.col_int(#{st}, 3) }"
      emit "rt.Sqlite.reset(#{st})"
      { there:, id:, file:, kind:, size: }
    end
    def signed_blob(s, b) = hold("rt.w_token(mut cx.rt, cx.facts.text(#{s[:key]}), #{s[:sha1]}, #{s[:enc]}, rt.w_int_text(mut cx.rt, #{b[:id]}), Option.Some(#{text("blob_id")}), #{s[:till]})?", :str)
    def variable_code(b) = "rt.w_among(cx.rt, #{b[:kind]}, #{text(Facts::Asks.storage_kinds(nil).lines[0].chomp)})"
    # What a variant is asked to do, as its key carries it: the format first, which the file itself says unless the
    # variant names one.
    def variant_ask(owner, name, arg, n)
      c = owner.type[1]
      v = expr(arg)
      asked =
        if v.lit.is_a?(Symbol) && !v.parts
          named = @app.model(c).reflect_on_attachment(name.to_sym).named_variants[v.lit] or nope("the variant #{v.lit}, which #{c}##{name} does not have", n)
          named.transformations
        elsif v.type == :options && v.lit.is_a?(Hash)
          spelled_out(v, n)
        else nope("a variant asked for with #{show(v.type)}", n) end
      asked = asked.deep_symbolize_keys
      json = ActiveSupport::JSON.encode(asked.except(:format))
      nope("a variant that asks for what JSON cannot say", n) unless JSON.parse(json) == JSON.parse(JSON.generate(asked.except(:format).deep_stringify_keys)) && json.match?(/\A\{.*\}\z/m) && !json.match?(/[<>&\\]|\\u/)
      [asked.key?(:format) ? asked[:format].to_s : nil, json[1..-2]]
    rescue Unsupported
      raise
    rescue StandardError => e
      nope("a variant asked for in a way of its own (#{e.class})", n)
    end

    # A value the source spells out whole, as Ruby has it.
    def spelled_out(v, n)
      return v.lit.to_h { |k, x| [k, spelled_out(x, n)] } if v.type == :options && v.lit.is_a?(Hash)
      return v.parts[1].map { spelled_out(_1, n) } if v.parts && v.parts[0] == :list
      return v.lit if [Symbol, String, Integer, Float, TrueClass, FalseClass].any? { v.lit.is_a?(_1) } && !v.parts
      return nil if v.type == :nil
      nope("a variant asked for with what is worked out when the program runs", n)
    end
    # record.photo.blob, and the key the file is kept under: photo.blob&.key, photo.key. Nothing where no file is
    # attached, or where the record itself may be nothing (board&.image&.blob&.key).
    def static?(v) = v.type == :attached_blob || super
    # A blob is nil where no file is attached.
    def nil_query(me) = me.type == :attached_blob ? V.new("#{blob_key(me, nil).code}.is_none()", :bool) : super
    def blob_key(me, n)
      owner, name = me.lit
      c = bare(owner.type)[1]
      out, st = tmp, tmp
      emit "let #{out}: Option<rt.S> = .None"
      x = opt?(owner.type) ? tmp : nil
      emit "if #{owner.code} is .Some(#{x}) {" if x
      o = x ? V.new(x, owner.type[1]) : owner
      sql = "SELECT b.\"key\" FROM \"active_storage_blobs\" b INNER JOIN \"active_storage_attachments\" a ON a.\"blob_id\" = b.\"id\" " \
            "WHERE a.\"record_id\" = ? AND a.\"record_type\" = '#{@app.model(c).polymorphic_name}' AND a.\"name\" = '#{name}' LIMIT 1"
      emit "let #{st}: u64 = cx.rt.sql(#{text(sql)})?"
      emit "cx.rt.bind(#{st}, 1, rt.int_bind(#{rec(o)}.c_id))"
      emit "if #{rec(o)}.c_id.is_some() && cx.rt.step(#{st})? { #{out} = cx.rt.col_str(#{st}, 0) }"
      emit "rt.Sqlite.reset(#{st})"
      emit "}" if x
      V.new(out, [:opt, :str])
    end
    def attached_blob_call(me, n, args, used)
      return nil unless args.empty? && n.block.nil?
      case n.name
      when :key then blob_key(me, n)
      when :nil?, :blank? then V.new("#{blob_key(me, n).code}.is_none()", :bool)
      when :present? then V.new("#{blob_key(me, n).code}.is_some()", :bool)
      end
    end
    def attached_call(me, n, args, used)
      if args.empty? && n.block.nil?
        return V.new(nil, :attached_blob, me.lit) if n.name == :blob
        return blob_key(me, n) if n.name == :key
      end
      return super unless STORAGE_ASKS.include?(n.name) && n.block.nil?
      owner, name = me.lit
      nope("`#{n.name}` on a file of a record that may be nil", n) if opt?(owner.type)
      nope("`#{n.name}` with #{args.size} arguments", n) unless args.size == (n.name == :variant ? 1 : 0)
      s = storage(n)
      ask = n.name == :variant ? variant_ask(owner, name, args[0], n) : nil
      b = blob_of(me, n)
      case n.name
      when :variable? then hold("(if #{b[:there]} { Option.Some(#{variable_code(b)}) } else { Option<bool>.None })", [:opt, :bool])
      when :content_type then hold("(if #{b[:there]} { #{b[:kind]} } else { Option<rt.S>.None })", [:opt, :str])
      when :byte_size then hold("(if #{b[:there]} { #{b[:size]} } else { Option<i64>.None })", [:opt, :int])
      when :variant
        format, rest = ask
        out = tmp
        emit "let #{out}: Option<u32> = .None"
        emit "if #{b[:there]} {"
        emit "if !#{variable_code(b)} { fail cx.rt.elsewhere(\"a variant of a file that can have none\") }"
        fmt = format ? text(format) : hold("rt.w_variant_format(mut cx.rt, #{b[:kind]}, #{b[:file]}, #{text(Facts::Asks.storage_kinds(nil).lines[1..].join)})?", :str).code
        data = hold("rt.w_variation(mut cx.rt, #{fmt}, #{text(rest)})", :str)
        key = hold("rt.w_token(mut cx.rt, cx.facts.text(#{s[:key]}), #{s[:sha1]}, #{s[:enc]}, #{data.code}, Option.Some(#{text("variation")}), Option<i64>.None)?", :str)
        sid = signed_blob(s, b)
        emit "#{storage_pool}.push((#{sid.code}, #{key.code}, rt.w_file_name(mut cx.rt, #{b[:file]})?))"
        emit "#{out} = Option.Some((#{storage_pool}.len() - 1).to_u32())"
        emit "}"
        V.new(out, [:opt, :variant])
      end
    end

    # The address of a file or of a variant.
    def storage_link(v, mode, full, n)
      s = storage(n)
      mode ||= s[:route]
      route = ->(name) { @app.routes.find { _1.name == name } || nope("the route #{name}, which the app does not have", n) }
      if v.type == :variant
        v = held(v)
        at = "#{storage_pool}[#{v.code}.to_u64()]"
        r = route.(mode == "proxy" ? "rails_blob_representation_proxy" : "rails_blob_representation")
        return storage_path(r, [V.new("#{at}.0", :str), V.new("#{at}.1", :str), V.new("#{at}.2", :str)], full)
      end
      b = blob_of(v, n)
      emit "if !#{b[:there]} { fail cx.rt.elsewhere(\"the address of a file that is not attached\") }"
      r = route.(mode == "proxy" ? "rails_service_blob_proxy" : "rails_service_blob")
      storage_path(r, [signed_blob(s, b), hold("rt.w_file_name(mut cx.rt, #{b[:file]})?", :str)], full)
    end
    # The route's own beginning, and after it each part as an address carries it. A file's name has no slash left in
    # it, so the part of any length at the end is written as any other part is.
    def storage_path(r, vals, full)
      head = r.journey.path.spec.to_s[/\A[^:*(]*/]
      parts = full ? [hold("cx.rt.str(cx.rt.base)", :str)] : []
      parts << head
      vals.each_with_index { |v, i| parts << "/" if i.positive?; parts << hold("cx.rt.path_part(#{v.code})", :str) }
      V.new(nil, :str, nil, parts)
    end
    def free_call(n, args, used)
      how = n.receiver.nil? && n.block.nil? ? STORAGE_LINKS[n.name] : nil
      # only_path: given to a _path helper changes nothing (Rails keeps the path of what the route gives either way).
      if how && args.size == 2 && args[1].is_a?(Prism::KeywordHashNode) && n.name.to_s.end_with?("_path")
        o = expr(args[1])
        if o.type == :options && o.lit.keys == [:only_path] && [true, false].include?(o.lit[:only_path].lit)
          args = args[0, 1]
          n = Hashes::Rewritten.new(n, args, nil, n.name)
        end
      end
      return super unless how && args.size == 1 && !args[0].is_a?(Prism::KeywordHashNode) && !args[0].is_a?(Prism::SplatNode)
      v = expr(args[0])
      v = need(settle(v), n.name) if v.type == [:opt, :variant]
      # One of several kinds, a variant among them: each as Rails' own helper takes it. A text is its own address.
      if any?(v.type) && kinds_of(v.type).include?(:variant) && n.name == :url_for
        return fan(held(settle(v))) { |x| x.type == :variant ? storage_link(x, nil, !view?, n) : %i[str safe].include?(x.type) ? x : nope("url_for of #{show(x.type)}", n) }
      end
      unless v.type == :variant || v.type == :attached
        it = given(v, n)
        return super(Hashes::Rewritten.new(n, [it], nil, n.name), [it], used)
      end
      mode, full = how
      # url_for gives a whole address in a controller and a path on a page, as Rails' two url_for do.
      full = !view? if full.nil?
      storage_link(v, mode, full, n)
    end
  end
  class Compiler
    prepend Storage
  end
  module Facts::Asks
    module_function
    # "plain/DIGEST/ENC/LASTS/ROUTE" when a file's signed id and a variant's key are, byte for byte, what compiled code
    # writes: LASTS how long an address counts (none, or seconds), ROUTE redirect or proxy, as the app has it.
    def storage_shape(_app)
      v = ActiveStorage.verifier
      return "other" unless v.instance_of?(ActiveSupport::MessageVerifier) && ActiveStorage::Blob.signed_id_verifier.equal?(v)
      secret, digest = v.instance_variable_get(:@secret), v.instance_variable_get(:@digest).to_s.upcase
      return "other" unless secret.is_a?(String) && %w[SHA1 SHA256].include?(digest) && v.instance_variable_get(:@rotations).to_a.empty?
      sign = ->(enc, e) { b = b64(enc, e); "#{b}--#{OpenSSL::HMAC.hexdigest(digest, secret, b)}" }
      at = Time.utc(2030, 1, 2, 3, 4, 5, 678_999)
      samples = [
        ['{"_rails":{"data":1,"pur":"blob_id"}}', v.generate(1, purpose: "blob_id")],
        ['{"_rails":{"data":12345,"exp":"2030-01-02T03:04:05.678Z","pur":"blob_id"}}', v.generate(12_345, purpose: "blob_id", expires_at: at)],
        ['{"_rails":{"data":{"format":"png","resize_to_limit":[100,100]},"pur":"variation"}}', ActiveStorage::Variation.encode({ format: "png", resize_to_limit: [100, 100] })],
        ['{"_rails":{"data":{"format":"JPG"},"pur":"variation"}}', ActiveStorage::Variation.encode({ format: "JPG" })]
      ]
      enc = [0, 1].find { |e| samples.all? { |env, real| sign.(e, env) == real } } or return "other"
      d = ActiveStorage.urls_expire_in
      lasts = d.nil? ? "none" : d.respond_to?(:parts) && (d.parts.keys - %i[seconds minutes hours]).empty? && d.parts.values.all?(Integer) ? d.to_i.to_s : (return "other")
      route = { rails_storage_redirect: "redirect", rails_storage_proxy: "proxy" }[ActiveStorage.resolve_model_to_route] or return "other"
      gem = ->(m) { ActiveStorage::Blob.instance_method(m).source_location&.first.to_s.include?("/activestorage-") }
      return "other" unless ActiveStorage.draw_routes && gem.(:signed_id) && gem.(:filename) && ActiveStorage::Blob.combine_signed_id_purposes(:blob_id) == "blob_id"
      "plain/#{digest}/#{enc}/#{lasts}/#{route}"
    rescue StandardError
      "other"
    end
    def storage_key(_app) = ActiveStorage.verifier.instance_variable_get(:@secret).unpack1("H*")
    # The kinds of file a variant can be made of, on the first line; then a line for each kind a browser shows as it
    # is: the kind, the ending a variant of it has when the file's own ending says nothing, and the endings that say it.
    def storage_kinds(_app)
      web = ActiveStorage.web_image_content_types.map do |t|
        "#{t}\t#{Marcel::Magic.new(t).extensions.first}\t#{Marcel::EXTENSIONS.select { |_, kind| kind == t }.keys.sort.join(",")}\n"
      end
      "#{ActiveStorage.variable_content_types.join(",")}\n#{web.join}"
    end
  end
end
