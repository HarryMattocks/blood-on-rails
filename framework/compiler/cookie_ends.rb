module Bor
  # A session cookie with an end (`session_store :cookie_store, expire_after: 20.years`). Rack writes it again on every
  # request that came with one it could read, with `expires` Time.now + expire_after, and Rails seals the same moment
  # into it (runtime/web.blood, session_end). The end is a number of seconds, minutes or hours, or of years: years move
  # the wall clock of the server's zone, which is worked out here where that zone keeps one offset through those years
  # (asked at the start); anywhere else such a cookie is Rails' to write.
  module CookieEnds
    # [seconds, years], or nil for an end of another shape.
    def self.ends
      # A session kept elsewhere has its own way with the cookie (dbsessions.rb, quiet.rb).
      return nil if SessionRows.shape || QuietStore.of
      e = Rails.application.config.session_options[:expire_after]
      return nil if e.nil?
      # A Duration says it is an Integer too: it is asked first.
      unless e.instance_of?(ActiveSupport::Duration)
        return e.instance_of?(Integer) && e.positive? ? [e, 0] : nil
      end
      return nil unless e.to_i.positive?
      parts = e.parts
      return [0, parts[:years]] if parts.keys == [:years] && parts[:years].is_a?(Integer)
      return [e.to_i, 0] if (parts.keys - %i[hours minutes seconds]).empty? && parts.values.all?(Integer)
      nil
    end
    def main_for(main)
      e = CookieEnds.ends or return super
      super.sub("r.kinds = %KINDS%") { "r.kinds = %KINDS%\nr.cookie_for = #{e[0]}\nr.cookie_years = #{e[1]}" }
    end
    def learned
      e = CookieEnds.ends
      return super unless e && e[1].positive?
      i = facts.value(["process_zone", e[1]], "the offset of the server's zone through #{e[1]} years") or nope("the server's zone")
      super.sub("\ncx.facts.on = true\n", "\ncx.rt.cookie_zone = cx.facts.int(#{i})\ncx.facts.on = true\n")
    end
  end
  class App
    prepend(Module.new do
      # An end the compiled server writes as Rack does.
      def own_session_options = CookieEnds.ends ? super.except(:expire_after) : super
    end)
  end
  module Facts::Asks
    module_function
    # The server's offset from UTC, where its zone keeps that one through the next `years` (and the one before);
    # 999999 where it moves its clock.
    def process_zone(_app, years)
      now = Time.now
      off = now.utc_offset
      (now.year - 1..now.year + years.to_i + 1).all? { |y| Time.local(y, 1, 1).utc_offset == off && Time.local(y, 7, 1).utc_offset == off } ? off : 999_999
    end
  end
  class Compiler
    prepend CookieEnds
  end
end
