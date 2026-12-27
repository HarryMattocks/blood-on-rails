module Bor
  # Sits in front of the Rails app when it runs behind the native server, and puts back the
  # headers the native proxy could not carry under their own names.
  class Behind
    def initialize(app) = @app = app

    def call(env)
      if (host = env.delete("HTTP_X_BOR_HOST"))
        env["HTTP_HOST"] = host
        name, port = host.match(/\A(.*?)(?::(\d+))?\z/).captures
        env["SERVER_NAME"] = name
        env["SERVER_PORT"] = port || (env["rack.url_scheme"] == "https" ? "443" : "80")
      end
      env.delete("HTTP_X_BOR_ABSENT").to_s.split.each do |h|
        env.delete(h == "content-type" ? "CONTENT_TYPE" : "HTTP_#{h.upcase.tr("-", "_")}")
      end
      @app.call(env)
    end
  end
end
