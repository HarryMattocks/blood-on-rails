module Bor
  # authenticate_with_http_token and authenticate_with_http_basic in a controller: without an Authorization header
  # (request.authorization: HTTP_AUTHORIZATION; the others it reads are set by servers, not sent) there is nothing to
  # read and the block is not run: nil. A request that has one is Rails' to read.
  module HttpAuths
    NIL = V.new(".None", :nil).freeze
    def do_authenticate_with_http_token(n, args) = no_authorization(n, args, :token)
    def do_authenticate_with_http_basic(n, args) = no_authorization(n, args, :basic)
    def no_authorization(n, args, kind)
      nope("authenticate_with_http_#{kind} outside a controller", n) unless @fn.kind == :controller
      nope("authenticate_with_http_#{kind} with these arguments", n) unless args.empty? || (kind == :token && args.size == 1 && args[0].is_a?(Prism::KeywordHashNode))
      (@headers ||= {})["authorization"] = true
      emit "if cx.rt.header(\"authorization\") is .Some(_) { fail cx.rt.elsewhere(\"a request with an Authorization header\") }"
      NIL
    end
  end
  class Compiler
    prepend HttpAuths
  end
end
