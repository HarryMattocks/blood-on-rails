# frozen_string_literal: true
# Times, dates and sets in what the cache holds: a time in a zone as Marshal writes ActiveSupport::TimeWithZone, a date as
# it writes Date, a set as it writes Set (Ruby 3.3: an object with a hash of its things), so that Rails reads what compiled code wrote and the other way round. A time here is one in the
# app's zone, which has to be UTC for it to be written; one in another zone carries its zone. A Time of Ruby's own
# (Time.now, Time.at), and a time finer than a microsecond, are Rails' to read.
module Bor
  module CacheTimes
    def cacheable?(t) = %i[time ztime date].include?(t) || (set?(t) && (t[1] == :nil || cacheable?(t[1]))) || super
    def cached_kinds(t) = %i[time ztime].include?(t) ? [10] : t == :date ? [12] : set?(t) ? [13] : super
    def to_cached(v, n)
      v = real(v)
      if set?(v.type)
        nope("#{show(v.type)} in the cache", n) unless cacheable?(v.type)
        out = tmp
        emit "let #{out}: u32 = cx.rt.mv_set()"
        walk(listed(held(v))) { |x| emit "cx.rt.mv_push(#{out}, #{to_cached(x, n)})" } unless v.type[1] == :nil
        return out
      end
      case v.type
      when :time
        nope("a time in the cache, where the app's zone is not UTC", n) unless Facts::Asks.app_zone(nil) == "UTC"
        facts.same(["app_zone"], "the app's time zone")
        "cx.rt.mv_time(#{settle(v).code}, #{text("UTC")}, 0)"
      when :ztime
        z = held(v)
        "cx.rt.mv_time(#{z.code}.t, cx.rt.zone_name(#{z.code}.z), cx.rt.zone_offset(#{z.code})?)"
      when :date then "cx.rt.mv_date(#{settle(v).code})"
      else super end
    end
    # A cache key that is a number with a point, or a list made when the program runs: its things with / between.
    def cache_part(v, n, inside)
      v = settle(v)
      return v.lit.to_s if v.lit.is_a?(Float) && !v.parts
      return V.new(nil, :str, nil, [v]) if v.type == :float
      # A list that may be nil: nil alone is no key (Rails' to refuse); inside a list it is nothing between its strokes.
      if opt?(v.type) && arr?(v.type[1]) && !v.parts
        v = held(v)
        x = tmp
        unless inside
          emit "let .Some(#{x}) = #{v.code} else { fail cx.rt.elsewhere(\"nil as a cache key\") }"
          return cache_part(V.new(x, v.type[1]), n, inside)
        end
        r = hold(text(""), :str)
        code, y = lines { z = cache_part(V.new(x, v.type[1]), n, true); z.is_a?(String) ? from_ruby(z) : settle(V.new(nil, :str, nil, [z])) }
        emit "if #{v.code} is .Some(#{x}) {"
        @fn.lines.concat(code)
        emit "#{r.code} = #{y.code}"
        emit "}"
        return r
      end
      return super unless arr?(v.type) && !v.parts
      return (inside ? "" : nope("an empty list as a cache key", n)) if v.type[1] == :nil
      v = held(v)
      emit "if #{len(v)} == 0 { fail cx.rt.elsewhere(\"an empty list as a cache key\") }" unless inside
      pieces = new_list(:str)
      walk(v) do |x|
        z = cache_part(x, n, true)
        z = z.is_a?(String) ? from_ruby(z) : settle(V.new(nil, :str, nil, [z]))
        emit "#{slot(arrays(:str), pieces)}.push(#{z.code})"
      end
      join = Prism.parse("x.join('/')").value.statements.body[0]
      settle(typed_call(pieces, join, join.arguments.arguments, true))
    end
    def from_cached(x, t, n)
      if set?(t)
        emit "if cx.rt.mv_kind(#{x}) != 13#{" || cx.rt.mv_len(#{x}) != 0" if t[1] == :nil} { fail cx.rt.mv_other() }"
        return V.new("0", t) if t[1] == :nil
        out = hold("#{arrays(t[1])}_new([])", [:arr, t[1]])
        i, kid = tmp, tmp
        code, v = lines { @fn.depth += 1; r = held(from_cached(kid, t[1], n)); @fn.depth -= 1; r }
        emit "let #{i}: u64 = 0"
        emit "while #{i} < cx.rt.mv_len(#{x}) {"
        emit "let #{kid} = cx.rt.mv_at(#{x}, #{i})"
        emit "#{i} += 1"
        @fn.lines.concat(code)
        emit "#{slot(arrays(t[1]), out)}.push(#{coerce(v, t[1]).code})"
        emit "}"
        return V.new(out.code, t)
      end
      return super unless %i[time ztime date].include?(t)
      other = "fail cx.rt.mv_other()"
      case t
      when :date
        emit "if cx.rt.mv_kind(#{x}) != 12 { #{other} }"
        hold("cx.rt.mv_n(#{x})", :date)
      when :time
        nope("a time out of the cache, where the app's zone is not UTC", n) unless Facts::Asks.app_zone(nil) == "UTC"
        facts.same(["app_zone"], "the app's time zone")
        emit "if cx.rt.mv_kind(#{x}) != 10 || !cx.rt.mv_utc(#{x}) { #{other} }"
        hold("cx.rt.mv_n(#{x})", :time)
      else
        emit "if cx.rt.mv_kind(#{x}) != 10 { #{other} }"
        z = hold("(cx.rt.zone(cx.rt.mv_s(#{x}), #{zone_table}) ?? fail cx.rt.elsewhere(\"a cached time in a zone there is not\"))", :zone)
        hold("rt.Zt { t: cx.rt.mv_n(#{x}), z: #{z.code} }", :ztime)
      end
    end
  end
  class Compiler
    prepend CacheTimes
  end
  module Facts::Asks
    module_function
    def app_zone(_app) = Time.zone_default&.name.to_s
  end
end
