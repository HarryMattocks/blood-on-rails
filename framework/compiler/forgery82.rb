module Bor
  # Rails 8.2's forgery protection: verify_authenticity_token only marks that it ran, verify_request_for_forgery_protection
  # checks the request (Rt.verify_forgery: Sec-Fetch-Site, the origin, and a token where the strategy is
  # :header_or_legacy_token), and append_sec_fetch_site_to_vary_header adds to Vary after the action.
  module Forgery82
    NIL = V.new(".None", :nil).freeze
    def forgery82? = ActionController::RequestForgeryProtection.private_method_defined?(:verify_request_for_forgery_protection) || ActionController::RequestForgeryProtection.method_defined?(:verify_request_for_forgery_protection)
    def forgery82_run(filter, kind, k, list, i)
      if filter == :append_sec_fetch_site_to_vary_header
        raise Unsupported.new("append_sec_fetch_site_to_vary_header as a #{kind} callback", k.name) unless kind == :after
        return -> { emit "cx.rt.vary_sec_fetch()"; NIL }
      end
      raise Unsupported.new("verify_request_for_forgery_protection as a #{kind} callback", k.name) unless kind == :before
      mark = list[0...i].find { |kd, f, _| kd == :before && f == :verify_authenticity_token }
      # Without the mark (verify_authenticity_token skipped on its own) Rails only warns.
      return -> { NIL } unless mark
      raise Unsupported.new("verify_authenticity_token with conditions other than its check's", k.name) unless mark[2] == list[i][2]
      lambda do
        # A GET is marked for the check of what it answers (verify_same_origin_request).
        emit "cx.rt.origin_marked = cx.rt.method == \"GET\""
        if_guarded do
          facts.same(["forgery82", k.name], "the forgery protection of #{k.name}")
          (@headers ||= {})["sec-fetch-site"] = true
          strategy, origin_check, trusted, secure = Facts::Asks.forgery82(@app, k.name)
          emit "cx.rt.verify_forgery(#{strategy == "header_only"}, #{origin_check}, #{secure}, [#{trusted.map { q(_1) }.join(", ")}])?"
        end
        NIL
      end
    end
  end
  module Facts::Asks
    module_function
    def forgery82(_app, cls)
      k = Object.const_get(cls)
      [k.forgery_protection_verification_strategy.to_s, !!k.forgery_protection_origin_check, Array(k.forgery_protection_trusted_origins).map(&:to_s), !!ActionDispatch::Http::URL.secure_protocol]
    end
  end
  class Compiler
    prepend Forgery82
  end
end
