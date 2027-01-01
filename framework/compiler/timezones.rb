module Bor
  # Times in a zone other than UTC. The zones are those Rails itself knows where the app is served: the helper sends
  # their tables with the other facts. A time in a zone is the moment and the zone, and its hours are worked out when asked.
  module TimeZones
    NIL = V.new(".None", :nil).freeze
    def blood(t) = t == :ztime ? "rt.Zt" : %i[moment dspan day_count].include?(t) ? "i64" : super
    def zero(t) = t == :ztime ? "rt.Zt { t: 0, z: 0 }" : super
    def show(t) = { ztime: "Time in a zone", zone: "TimeZone", dspan: "a number of days" }[t] || super

    def zones = @zones_at = facts.value(["zones"], "the time zones Rails knows") || nope("the time zones Rails knows")
    def zone_table = "cx.facts.text(#{zones})"
    # A zone by its name; nil for one there is not.
    def zone_named(v, node)
      v = settle(v)
      return NIL if v.type == :nil
      nope("a time zone from #{show(v.type)}", node) unless %i[str sym].include?(bare(v.type))
      return hold("cx.rt.zone(#{v.code}, #{zone_table})", [:opt, :zone]) unless opt?(v.type)
      hold("(match #{v.code} { .Some(x) => cx.rt.zone(x, #{zone_table}), .None => .None })", [:opt, :zone])
    end
    # The zone an argument names: a zone, or its name. nil is no zone at all, and the time stays as it is, in UTC.
    def zone_of(node, n)
      v = settle(expr(node))
      return V.new("cx.rt.zone_utc(#{zone_table})", :zone) if v.type == :nil
      v = zone_named(v, n).then { |z| V.new("(#{z.code} ?? #{"fail cx.rt.elsewhere(\"a time zone there is not\")"})", :zone) } if %i[str sym].include?(v.type)
      return hold("(#{v.code} ?? cx.rt.zone_utc(#{zone_table}))", :zone) if v.type == [:opt, :zone]
      nope("a time zone from #{show(v.type)}", n) unless v.type == :zone
      hold(v.code, :zone)
    end
    # A plain time and a time in the app's zone lie the same way here where that zone is UTC: which of the two it is
    # cannot be said, so what only one of them answers to, or is, stays Rails'.
    def responds(me, name, n)
      if bare(me.type) == :time && Time.method_defined?(name) != ActiveSupport::TimeWithZone.method_defined?(name)
        nope("respond_to?(:#{name}) of a time, which may be in a zone or not", n)
      end
      super
    end
    def kind_test(me, k, n)
      nope("whether a time is a TimeWithZone", n) if k.is_a?(Class) && k <= ActiveSupport::TimeWithZone && bare(me.type) == :time
      super
    end
    def ruby_kind(t) = t == :ztime ? [ActiveSupport::TimeWithZone] : super
    def in_zone(t, z) = hold("rt.Zt { t: #{t.code}, z: #{z.code} }", :ztime)
    def moment(v) = V.new("#{v.code}.t", :time)
    def wall(v) = hold("cx.rt.zone_wall(#{v.code})?", :time)
    def from_wall(t, z) = hold("cx.rt.zone_local(#{t}, #{z})?", :ztime)

    def class_call(me, n, args, used)
      k = me.type[1]
      if k == ActiveSupport::TimeZone && n.name == :[] && args.size == 1 then return zone_named(expr(args[0]), n) end
      if k == Time && n.name == :zone && args.empty?
        nope("Time.zone, which is #{Rails.application.config.time_zone}", n) unless Rails.application.config.time_zone == "UTC"
        return V.new("cx.rt.zone_utc(#{zone_table})", :zone, :utc)
      end
      if k == Date && %i[yesterday tomorrow].include?(n.name) && args.empty?
        return V.new("(rt.floor_div(cx.rt.now, 86_400_000_000) #{n.name == :yesterday ? "-" : "+"} 1)", :date)
      end
      if k == Process && n.name == :clock_gettime && args.size == 1
        nope("a clock other than the monotonic one", n) unless args[0].slice.delete_prefix("::") == "Process::CLOCK_MONOTONIC"
        return hold("(std.sys.Clock.now().to_f64() / 1.0e9)", :float)
      end
      # A date read from a text. Written plainly, year, month and day; Rails knows the other ways.
      if k == Date && %i[iso8601 parse].include?(n.name) && args.size == 1
        s = need(settle(expr(args[0])), n.name)
        nope("Date.#{n.name} of #{show(s.type)}", n) unless %i[str safe].include?(s.type)
        return hold("cx.rt.read_date(#{s.code})?", :date)
      end
      # Ruby's own clock runs in the machine's zone: it may only be asked for the moment.
      if k == Time && n.name == :at && args.size == 1
        s = need(expr(args[0]), :at)
        return hold("(#{s.code} * 1_000_000)", :moment) if s.type == :int
      end
      super
    end
    def moment_call(me, n, args, used)
      t = V.new(me.code, :time)
      case n.name
      when :utc, :getutc, :gmtime then t if args.empty?
      when :in_time_zone, :to_i then time_call(t, n, args, used)
      end
    end

    def time_call(me, n, args, used)
      if args.empty? && EDGES.include?(n.name)
        me = held(me)
        d = turning("rt.floor_div(#{me.code}, 86_400_000_000)", n.name)
        return hold(n.name.to_s.match?(/end|sunday/) ? "(#{d} + 1) * 86_400_000_000 - 1" : "#{d} * 86_400_000_000", :time)
      end
      if args.empty? && STEPS.include?(n.name)
        k = { next_month: "1", prev_month: "0 - 1", last_month: "0 - 1", next_year: "12", prev_year: "0 - 12", last_year: "0 - 12" }[n.name]
        return hold("rt.months_on(#{me.code}, #{k})", :time)
      end
      case n.name
      when :beginning_of_minute, :at_beginning_of_minute then return V.new("(rt.floor_div(#{me.code}, 60_000_000) * 60_000_000)", :time)
      when :in_time_zone then return args.empty? ? me : in_zone(me, zone_of(args[0], n))
      when :iso8601, :xmlschema
        return clock(me, "%Y-%m-%dT%H:%M:%S#{digits_of(args, n)}Z", n)
      when :to_date then return super
      when :all_day then return V.new(nil, :bounds, nil, [hold("rt.floor_div(#{me.code}, 86_400_000_000) * 86_400_000_000", :time), hold("(rt.floor_div(#{me.code}, 86_400_000_000) + 1) * 86_400_000_000 - 1", :time)])
      when :beginning_of_day, :midnight, :at_beginning_of_day then return V.new("(rt.floor_div(#{me.code}, 86_400_000_000) * 86_400_000_000)", :time)
      when :end_of_day then return V.new("((rt.floor_div(#{me.code}, 86_400_000_000) + 1) * 86_400_000_000 - 1)", :time)
      when :beginning_of_hour then return V.new("(rt.floor_div(#{me.code}, 3_600_000_000) * 3_600_000_000)", :time)
      when :min, :sec then return V.new("rt.civil(#{me.code}).#{n.name == :min ? "i" : "s"}", :int) if args.empty?
      when :wday then return V.new("rt.modulo(rt.floor_div(#{me.code}, 86_400_000_000) + 4, 7)", :int)
      when :today? then return V.new("(rt.floor_div(#{me.code}, 86_400_000_000) == rt.floor_div(cx.rt.now, 86_400_000_000))", :bool)
      when :to_i then return V.new("rt.floor_div(#{me.code}, 1_000_000)", :int)
      when :utc, :getutc, :to_time, :to_datetime, :round then return me if args.empty? && n.name != :round && n.name != :to_datetime
      when :before?, :after? then return binary(me, n.name == :before? ? :< : :>, expr(args[0]), n)
      when :between? then a, b = args.map { need(expr(_1), :between?) }; return and_of(binary(me, :>=, a, n), binary(me, :<=, b, n))
      end
      super
    end
    # The first and last day of the week, month, quarter or year a day is in. The week begins on Monday, as Rails has it
    # unless the app says otherwise.
    def turning(day, name)
      d = "(#{day})"
      c = "rt.civil(#{d} * 86_400_000_000)"
      case name
      when :beginning_of_month, :at_beginning_of_month then "rt.days_of(#{c}.y, #{c}.m, 1)"
      when :end_of_month, :at_end_of_month then "(rt.floor_div(rt.months_on(rt.days_of(#{c}.y, #{c}.m, 1) * 86_400_000_000, 1), 86_400_000_000) - 1)"
      when :beginning_of_year, :at_beginning_of_year then "rt.days_of(#{c}.y, 1, 1)"
      when :end_of_year, :at_end_of_year then "rt.days_of(#{c}.y, 12, 31)"
      when :beginning_of_week, :at_beginning_of_week, :monday, :end_of_week, :at_end_of_week, :sunday
        nope("weeks that begin on #{Date.beginning_of_week}") unless Date.beginning_of_week == :monday
        "(#{d} - rt.modulo(#{d} + 3, 7)#{" + 6" if %i[end_of_week at_end_of_week sunday].include?(name)})"
      when :next_month then "rt.floor_div(rt.months_on(#{d} * 86_400_000_000, 1), 86_400_000_000)"
      when :prev_month, :last_month then "rt.floor_div(rt.months_on(#{d} * 86_400_000_000, 0 - 1), 86_400_000_000)"
      when :next_year then "rt.floor_div(rt.months_on(#{d} * 86_400_000_000, 12), 86_400_000_000)"
      when :prev_year, :last_year then "rt.floor_div(rt.months_on(#{d} * 86_400_000_000, 0 - 12), 86_400_000_000)"
      end
    end
    EDGES = %i[beginning_of_month at_beginning_of_month end_of_month at_end_of_month beginning_of_year at_beginning_of_year end_of_year at_end_of_year beginning_of_week at_beginning_of_week monday end_of_week at_end_of_week sunday]
    STEPS = %i[next_month prev_month last_month next_year prev_year last_year]
    def and_of(a, b) = V.new("(#{a.code} && #{b.code})", :bool)
    def digits_of(args, n)
      return "" if args.empty?
      k = expr(args[0]).lit
      nope("iso8601(#{args[0].slice})", n) unless k.is_a?(Integer) && k.between?(0, 6)
      k.zero? ? "" : ".%#{k}N"
    end
    def date_call(me, n, args, used)
      if args.empty? && (EDGES + STEPS).include?(n.name) then return hold(turning(held(me).code, n.name), :date) end
      case n.name
      when :yday then return V.new("(#{me.code} - rt.days_of(rt.civil(#{me.code} * 86_400_000_000).y, 1, 1) + 1)", :int)
      when :cwday then return V.new("(rt.modulo(#{me.code} + 3, 7) + 1)", :int)
      when :mday then return V.new("rt.civil(#{me.code} * 86_400_000_000).d", :int)
      when :before?, :after? then return binary(me, n.name == :before? ? :< : :>, expr(args[0]), n)
      when :in_time_zone, :at_beginning_of_day, :beginning_of_day, :midnight
        return from_wall("#{me.code} * 86_400_000_000", zone_of(args[0], n).code) if args.any?
        return V.new("(#{me.code} * 86_400_000_000)", :time)
      when :end_of_day then return V.new("((#{me.code} + 1) * 86_400_000_000 - 1)", :time) if args.empty?
      when :all_day then return V.new(nil, :bounds, nil, [V.new("(#{me.code} * 86_400_000_000)", :time), V.new("((#{me.code} + 1) * 86_400_000_000 - 1)", :time)])
      end
      super
    end

    # What a length of time is made of matters in a zone: a day there may be 23 hours.
    UNITS = { second: :seconds, minute: :minutes, hour: :hours, day: :days, week: :weeks, fortnight: :weeks }
    def int_call(me, n, args, used)
      r = super
      unit = UNITS[n.name.to_s.chomp("s").to_sym] or return r
      return r unless r&.type == :span && r.lit.nil? && args.empty?
      V.new(r.code, %i[days weeks].include?(unit) ? :dspan : :span, me.lit.is_a?(Integer) ? me.lit.public_send(n.name) : [:unit, unit])
    end
    # Whole days, `:dspan`, are a length of time of which it stays known that they are days, wherever they are kept.
    def in_span(v) = v.type == :dspan ? V.new(v.code, :span, v.lit || [:unit, :days]) : v.type == [:opt, :dspan] ? V.new(v.code, [:opt, :span]) : v
    def dspan_call(me, n, args, used) = span_call(in_span(me), n, args, used)
    def from_ruby(x)
      return super unless x.is_a?(ActiveSupport::Duration) && x.parts.any? && (x.parts.keys - %i[days weeks]).empty? && x.parts.values.all?(Integer)
      V.new((x.to_i * 1_000_000).to_s, :dspan, x)
    end

    # ActiveSupport::TimeWithZone
    def ztime_call(me, n, args, used)
      me = held(me)
      if args.empty? && EDGES.include?(n.name)
        d = turning("rt.floor_div(#{wall(me).code}, 86_400_000_000)", n.name)
        return from_wall(n.name.to_s.match?(/end|sunday/) ? "(#{d} + 1) * 86_400_000_000 - 1" : "#{d} * 86_400_000_000", "#{me.code}.z")
      end
      at = ->(t) { time_call(t, n, args, used) }
      case n.name
      when :in_time_zone then args.empty? ? moment(me) : in_zone(moment(me), zone_of(args[0], n))
      when :utc, :getutc, :gmtime, :to_time then moment(me) if args.empty? && n.name != :to_time
      when :to_i, :past?, :future? then at.(moment(me))
      when :to_date, :year, :month, :day, :hour, :min, :sec, :wday, :strftime then n.name == :strftime ? clock(me, expr(args[0]).lit || nope("strftime with a computed format", n), n) : at.(wall(me))
      when :to_fs, :to_formatted_s then clock(me, { short: "%d %b %H:%M", long: "%B %d, %Y %H:%M", db: "%Y-%m-%d %H:%M:%S", number: "%Y%m%d%H%M%S" }[expr(args[0]).lit&.to_sym] || nope("to_fs(#{args[0]&.slice})", n), n).then { |v| expr(args[0]).lit.to_sym == :db ? nope("to_fs(:db) of a time in a zone", n) : v }
      when :iso8601, :xmlschema then zoned(me, ->(utc) { "%Y-%m-%dT%H:%M:%S#{digits_of(args, n)}#{utc ? "Z" : "%:z"}" }, n)
      when :to_s then zoned(me, ->(utc) { "%Y-%m-%d %H:%M:%S #{utc ? "UTC" : "%z"}" }, n)
      when :utc_offset, :gmt_offset then V.new("cx.rt.zone_offset(#{me.code})?", :int)
      when :zone then hold("cx.rt.zone_short(#{me.code})?", :str)
      when :time_zone then V.new("#{me.code}.z", :zone)
      when :today? then V.new("(rt.floor_div(#{wall(me).code}, 86_400_000_000) == rt.floor_div(cx.rt.now, 86_400_000_000))", :bool)
      when :beginning_of_day, :midnight, :at_midnight, :at_beginning_of_day then day_of(me, 0)
      when :end_of_day then end_of(me)
      when :all_day then V.new(nil, :bounds, nil, [day_of(me, 0), end_of(me)])
      when :change
        o = expr(args[0]).lit
        nope("change(#{o&.keys&.join(", ")})", n) unless o.is_a?(Hash) && (o.keys - %i[hour min sec]).empty?
        w = wall(me)
        part = ->(k, now) { o[k] ? hold(need(o[k], :to_i).code, :int).code : now }
        h = part.(:hour, "rt.civil(#{w.code}).h")
        m = part.(:min, o[:hour] ? "0i64" : "rt.civil(#{w.code}).i")
        s = part.(:sec, o[:hour] || o[:min] ? "0i64" : "rt.civil(#{w.code}).s")
        from_wall("rt.floor_div(#{w.code}, 86_400_000_000) * 86_400_000_000 + ((#{h}) * 3600 + (#{m}) * 60 + (#{s})) * 1_000_000", "#{me.code}.z")
      when :before?, :after? then binary(me, n.name == :before? ? :< : :>, expr(args[0]), n)
      when :between? then a, b = args.map { need(expr(_1), :between?) }; and_of(binary(me, :>=, a, n), binary(me, :<=, b, n))
      end
    end
    def day_of(me, more) = from_wall("(rt.floor_div(#{wall(me).code}, 86_400_000_000) + #{more}) * 86_400_000_000", "#{me.code}.z")
    # The last moment of the day: the clock says 23:59:59.999999, whatever was done to it in between.
    def end_of(me) = from_wall("(rt.floor_div(#{wall(me).code}, 86_400_000_000) + 1) * 86_400_000_000 - 1", "#{me.code}.z")
    # Two ways to write it: UTC, and any other zone.
    def zoned(me, f, n)
      out = tmp
      emit "let #{out} = rt.S { v: 0 }"
      a, x = lines { settle(clock(me, f.(true), n)) }
      b, y = lines { settle(clock(me, f.(false), n)) }
      emit "if cx.rt.zone_is_utc(#{me.code}) {"
      @fn.lines.concat(a)
      emit "#{out} = #{x.code} } else {"
      @fn.lines.concat(b)
      emit "#{out} = #{y.code} }"
      V.new(out, :str)
    end
    def clock(t, f, n)
      return super unless t.type == :ztime
      t = held(t)
      w = wall(t)
      ps = f.split(/(%%|%Z|%z|%:z|%s)/).reject(&:empty?).map do |x|
        case x
        when "%Z" then hold("cx.rt.zone_short(#{t.code})?", :str)
        when "%z", "%:z" then hold("cx.rt.zone_sign(#{t.code}, #{x == "%:z"})?", :str)
        when "%s" then V.new("rt.floor_div(#{t.code}.t, 1_000_000)", :int)
        when "%%" then "%"
        else settle(super(w, x, n)) end
      end
      V.new(nil, :str, nil, squeeze(ps))
    end

    def zone_call(me, n, args, used)
      # Rails' own zone, UTC: its times are plain ones.
      if me.lit == :utc
        r = zone_call(V.new(me.code, :zone), n, args, used)
        return hold("(match #{r.code} { .Some(x) => Option<i64>.Some(x.t), .None => .None })", [:opt, :time]) if r&.type == [:opt, :ztime]
        return r&.type == :ztime ? moment(held(r)) : r
      end
      me = held(me)
      case n.name
      when :name, :to_param then hold("cx.rt.zone_name(#{me.code})", :str)
      when :tzinfo then V.new(me.code, :tzinfo)
      when :now then in_zone(V.new("cx.rt.now", :time), me)
      when :today then V.new("rt.floor_div(#{wall(in_zone(V.new("cx.rt.now", :time), me)).code}, 86_400_000_000)", :date)
      when :local
        nope("local(#{args.map(&:slice).join(", ")})", n) unless args.size.between?(1, 6)
        y, mo, d, h, mi, s = args.map { need(expr(_1), :to_i).then { |v| return v if v.type == :never; v.type == :int ? v.code : nope("local from #{show(v.type)}", n) }.then { |c| hold(c, :int).code } }
        c = tmp
        day = hold("rt.days_of(#{y}, #{mo || "1i64"}, #{d || "1i64"})", :int)
        emit "let #{c} = rt.civil(#{day.code} * 86_400_000_000)"
        emit "if #{c}.m != #{mo || "1i64"} || #{c}.d != #{d || "1i64"} || #{h || "0i64"} < 0 || #{h || "0i64"} > 23 || #{mi || "0i64"} < 0 || #{mi || "0i64"} > 59 || #{s || "0i64"} < 0 || #{s || "0i64"} > 59 { fail cx.rt.elsewhere(\"a time there is not\") }"
        from_wall("(#{day.code} * 86_400 + (#{h || "0i64"}) * 3600 + (#{mi || "0i64"}) * 60 + (#{s || "0i64"})) * 1_000_000", me.code)
      when :parse
        return nil unless args.size == 1
        s = need(settle(expr(args[0])), :parse)
        nope("parse of #{show(s.type)}", n) unless %i[str safe].include?(s.type)
        w = held(hold("cx.rt.read_wall(#{s.code})?", [:opt, :time]))
        r = tmp
        emit "let #{r}: Option<rt.Zt> = .None"
        emit "if #{w.code} is .Some(x) { #{r} = .Some(cx.rt.zone_local(x, #{me.code})?) }"
        V.new(r, [:opt, :ztime])
      when :at then t = need(expr(args[0]), :at); in_zone(t.type == :ztime ? moment(t) : t.type == :time ? t : t.type == :int ? V.new("(#{t.code} * 1_000_000)", :time) : nope("at(#{show(t.type)})", n), me) if args.size == 1
      when :==, :eql? then o = settle(expr(args[0])); o.type == :zone ? V.new("cx.rt.same(cx.rt.zone_name(#{me.code}), cx.rt.zone_name(#{o.code}))", :bool) : nil
      end
    end
    def tzinfo_call(me, n, args, _used) = %i[name identifier to_s].include?(n.name) && args.empty? ? hold("cx.rt.zone_id(#{me.code})", :str) : nil

    # One day less another: Ruby gives a fraction, always of whole days.
    def day_count_call(me, n, args, used)
      i = V.new(me.code, :int)
      case n.name
      when :to_i, :to_int, :floor, :ceil, :round, :truncate, :numerator then i if args.empty?
      when :to_f then V.new("#{hold(me.code, :int).code}.to_f64()", :float)
      when :to_s then settle(V.new(nil, :str, nil, [i, "/1"]))
      when :abs, :-@ then V.new(int_call(i, n, args, used).code, :day_count)
      when :zero?, :positive?, :negative?, :clamp, :nonzero? then int_call(i, n, args, used) unless n.name == :clamp || n.name == :nonzero?
      end
    end
    def binary(a, op, b, n)
      if bare(a.type) == :date && bare(b.type) == :date && op == :-
        a, b = need(settle(a), op), need(settle(b), :coerce)
        return V.new("(#{a.code} - #{b.code})", :day_count)
      end
      if [a, b].any? { _1.type == :day_count }
        r = super(*[a, b].map { |v| v.type == :day_count ? V.new(v.code, :int) : v }.then { |x, y| [x, op, y] }, n)
        return r.type == :int ? V.new(r.code, :day_count) : r
      end
      return binary(in_span(a), op, in_span(b), n) if bare(a.type) == :dspan || bare(b.type) == :dspan
      return super unless [a, b].any? { |v| bare(v.type) == :ztime }
      a, b = settle(a), settle(b)
      return super if %i[== !=].include?(op) && (a.type == :nil || b.type == :nil)
      if %i[span mspan].include?(b.type)
        a = held(need(a, op))
        if (m = months(b)) then return from_wall("rt.months_on(#{wall(a).code}, #{op == :- ? "0 - #{m}" : m})", "#{a.code}.z") end
        parts = b.lit.is_a?(ActiveSupport::Duration) ? b.lit.parts.keys : b.lit.is_a?(Array) && b.lit[0] == :unit ? [b.lit[1]] : nope("a time in a zone and a length of time that is worked out", n)
        # Days and weeks go by the calendar, hours and less by the clock.
        return in_zone(V.new("(#{a.code}.t #{op} #{b.code})", :time), V.new("#{a.code}.z", :zone)) if (parts & %i[days weeks months years]).empty?
        nope("a length of days and hours together, in a zone", n) if (parts - %i[days weeks]).any?
        return from_wall("#{wall(a).code} #{op} #{b.code}", "#{a.code}.z")
      end
      a, b = [a, b].map { |v| bare(v.type) == :ztime ? moment(held(need(v, op))) : v }
      super(a, op, b, n)
    end
    def equal(a, b, no) = [a, b].any? { _1.type == :ztime } ? super(*[a, b].map { |v| v.type == :ztime ? moment(held(v)) : v }, no) : super
    def coerce(v, t, node = nil) = bare(t) == :span && bare(v.type) == :dspan ? super(in_span(v), t, node) : super
    def join(a, b, at = nil) = [a, b].map { bare(_1) }.sort_by(&:to_s) == %i[dspan span] ? super(*[a, b].map { |x| bare(x) == :dspan ? (opt?(x) ? [:opt, :span] : :span) : x }, at) : super
    def compare(a, b, n) = a.type == :ztime ? compare(moment(held(a)), moment(held(b)), n) : super
    def bind(v) = v.type == :ztime ? super(moment(held(v))) : super
    def for_column(c, k, v, node)
      v = settle(v)
      v = k.type == :date ? V.new("rt.floor_div(#{wall(held(v)).code}, 86_400_000_000)", :date) : moment(held(v)) if v.type == :ztime
      super(c, k, v, node)
    end
  end

  module Facts::Asks
    # Every zone Rails can be asked for by name, and the moments its clock changed, from 1970 to the end of 2036.
    def self.zones(_app)
      ActiveSupport::TimeZone.name
      from, to = Time.utc(1970), Time.utc(2037)
      names = TZInfo::Timezone.all_identifiers.to_h { [_1, _1] }.merge(ActiveSupport::TimeZone::MAPPING)
      data, at = [], {}
      out = names.sort.map do |name, id|
        tz = TZInfo::Timezone.get(id)
        first = tz.period_for_utc(from)
        list = [[0, first], *tz.transitions_up_to(to, from).map { |t| [t.at.to_i, t.offset] }]
        line = list.map { |s, o| "#{s},#{o.respond_to?(:observed_utc_offset) ? o.observed_utc_offset : o.utc_total_offset},#{o.dst? ? 1 : 0},#{o.abbreviation}" }.join(";")
        i = at[line] ||= (data << line).size - 1
        "#{name},#{id},#{i}"
      end
      "#{out.join("\n")}\n\n#{data.join("\n")}\n"
    end
  end
  class Compiler
    prepend TimeZones
  end
end
