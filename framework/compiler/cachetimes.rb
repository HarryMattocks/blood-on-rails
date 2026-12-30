# frozen_string_literal: true
# Times and dates in what the cache holds: a time in a zone as Marshal writes ActiveSupport::TimeWithZone, a date as
# it writes Date, so that Rails reads what compiled code wrote and the other way round. A time here is one in the
# app's zone, which has to be UTC for it to be written; one in another zone carries its zone. A Time of Ruby's own
# (Time.now, Time.at), and a time finer than a microsecond, are Rails' to read.
module Bor
  module CacheTimes
    def cacheable?(t) = %i[time ztime date].include?(t) || super
    def cached_kinds(t) = %i[time ztime].include?(t) ? [10] : t == :date ? [12] : super
    def to_cached(v, n)
      v = real(v)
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
    def from_cached(x, t, n)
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
