# Time. How one is kept, the calendar, the system's zones and strftime are in src/time.blood.
class Time
  include Comparable

  UTC__ = __ascii("UTC")
  CTIME__ = __ascii("%a %b %e %T %Y")
  IN_UTC__ = __ascii("%Y-%m-%d %H:%M:%S UTC")
  IN_ZONE__ = __ascii("%Y-%m-%d %H:%M:%S %z")
  PLAIN__ = __ascii("%Y-%m-%d %H:%M:%S")
  COMMON_YEARS__ = [
    [2034, 2035, 2036, 2031, 2032, 2027, 2033],
    [2026, 2027, 2033, 2034, 2035, 2030, 2031],
    [2026, 2032, 2033, 2034, 2035, 2030, 2036],
    [2035, 2030, 2036, 2026, 2032, 2033, 2034],
    [2033, 2034, 2035, 2030, 2036, 2026, 2032],
    [2036, 2026, 2032, 2033, 2034, 2035, 2030],
    [2035, 2030, 2036, 2026, 2032, 2033, 2034],
    [2032, 2033, 2034, 2035, 2030, 2036, 2026],
    [2030, 2036, 2026, 2032, 2033, 2034, 2035],
    [2034, 2035, 2030, 2036, 2026, 2032, 2033],
    [2026, 2032, 2033, 2034, 2035, 2030, 2036],
    [2030, 2036, 2026, 2032, 2033, 2034, 2035]
  ].freeze
  LEAP_FEBRUARIES__ = [2032, 2016, 2028, 2012, 2024, 2036, 2020].freeze

  class << self
    def now(in: (none = true; nil))
      t = __make(__clock, 0, nil, nil)
      return t if none

      zone = {in:}[:in]
      zone.nil? ? t : t.__in_zone(zone)
    end

    def at(time, subsec = false, unit = :microsecond, in: (none = true; nil))
      if !subsec.equal?(false)
        scale = __scale(unit)
        time = __exact(time)
        t = __make(__nanos(time) + __whole(__exact(subsec) * scale), 0, nil, nil)
      elsif __time?(time)
        t = __make(time.__ns, *time.__place)
      else
        t = __make(__nanos(__exact(time)), 0, nil, nil)
      end
      zone = none ? nil : {in:}[:in]
      zone.nil? ? t : t.__in_zone(zone)
    end

    def __utc(*args)
      year, fields, sub = __given(args)
      __make(__epoch(year, fields) * 1_000_000_000 + sub, 1, 0, UTC__)
    end

    def __local_time(*args)
      year, fields, sub = __given(args)
      __make(__local_ns(year, fields, sub), 0, nil, nil).__localtime
    end

    def __time?(value) = Time === value || __tm === value

    def __scale(unit)
      case unit
      when :nanosecond, :nsec then 1
      when :microsecond, :usec then 1_000
      when :millisecond then 1_000_000
      else raise ArgumentError, "unexpected unit: #{unit}"
      end
    end

    def __whole(n) = Rational === n && n.denominator == 1 ? n.numerator : n
    def __nanos(seconds) = __whole(seconds * 1_000_000_000)

    # A number of any kind as an Integer or a Rational, without rounding it.
    def __exact(value)
      return value if Integer === value
      return __whole(value) if Rational === value

      unless value.nil? || String === value
        if Numeric.__can?(value, :to_r)
          exact = value.__send__(:to_r)
          if Numeric.__can?(value, :to_int)
            return exact if Integer === exact
            return __whole(exact) if Rational === exact
          end
        else
          exact = Random.__to_int(value)
          return exact if exact
        end
      end
      raise TypeError, "can't convert #{Time.__class_of(value)} into an exact number"
    end

    # --- arguments ---

    def __bits(value, bits)
      value = Integer(value, 10) if String === value
      value = Integer.__int32(value)
      raise ArgumentError, "argument out of range" if value < 0 || value >= 1 << bits

      value
    end

    def __year(value) = String === value ? Integer(value, 10) : Integer.__int(value)

    # The whole seconds and the nanoseconds of an argument.
    def __seconds(value)
      return [__bits(value, 6), 0] if Integer === value || String === value

      whole, part = __exact(value).divmod(1)
      [__bits(whole, 6), __nanos(part)]
    end

    def __month(value)
      return __bits(value, 4) if Integer === value

      name = Time.__text(value)
      if name && !name.empty?
        value = name
        found = name.bytesize == 3 && %w[jan feb mar apr may jun jul aug sep oct nov dec].index { |m| m.casecmp(name) == 0 }
        return found + 1 if found
      end
      __bits(value, 4)
    end

    def __pack(mon, mday, hour, min, sec, wday, yday, dst)
      sec | min << 6 | hour << 12 | mday << 17 | mon << 22 | wday << 26 | yday << 29 | dst << 38
    end

    def __check(mon, mday, hour, min, sec)
      raise ArgumentError, "mon out of range" unless mon.__between?(1, 12)
      raise ArgumentError, "mday out of range" unless mday.__between?(1, 31)
      raise ArgumentError, "hour out of range" if hour > 24
      raise ArgumentError, "min out of range" if min > (hour == 24 ? 0 : 59)
      raise ArgumentError, "sec out of range" if sec > (hour == 24 ? 0 : 60)
    end

    def __check_offset(offset)
      raise ArgumentError, "utc_offset out of range" if offset <= -86400 || offset >= 86400

      offset
    end

    # The arguments of Time.utc and Time.local: [year, fields, nanoseconds].
    def __given(args)
      count = args.size
      if count == 10
        sec, min, hour, mday, mon, year, _, _, dst = args
        dst = dst ? 1 : 0
        wday = 0
      else
        raise ArgumentError, "wrong number of arguments (given #{count}, expected 1..8)" unless count.__between?(1, 8)

        year, mon, mday, hour, min, sec, usec = args
        dst = 3
        wday = 7
      end
      year = __year(year)
      mon = mon.nil? ? 1 : __month(mon)
      mday = mday.nil? ? 1 : __bits(mday, 5)
      # The 31st of a short month is the 1st of the next.
      last = case mon
             when 2 then __leap?(year) ? 29 : 28
             when 4, 6, 9, 11 then 30
             end
      if last && mday > last
        mday -= last
        mon += 1
      end
      hour = hour.nil? ? 0 : __bits(hour, 5)
      min = min.nil? ? 0 : __bits(min, 6)
      sub = 0
      if !usec.nil? && count == 7
        sec = sec.nil? ? 0 : __bits(sec, 6)
        usec = Integer(usec, 10) if String === usec
        sub = __whole(__exact(usec) * 1000)
      elsif sec.nil?
        sec = 0
      else
        sec, sub = __seconds(sec)
      end
      __check(mon, mday, hour, min, sec)
      raise ArgumentError, "subsecx out of range" if sub < 0 || sub >= 1_000_000_000

      [year, __pack(mon, mday, hour, min, sec, wday, 0, dst), sub]
    end

    def __leap?(year) = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)

    # --- the calendar, however far away ---

    # 400 years are always as long.
    def __epoch(year, fields, offset = 0)
      __second(year, fields, offset) || begin
        cycles, year = year.divmod(400)
        __second(year, fields, offset) + cycles * 12_622_780_800
      end
    end

    def __calendar(second)
      __fields(second) || begin
        cycles, second = second.divmod(12_622_780_800)
        year, fields = __fields(second)
        [year + cycles * 400, fields]
      end
    end

    # [year, fields, offset, zone] on the local clock. Where the system can't say it is guessed as CRuby does.
    def __local_clock(second)
      __local(second) || begin
        year, fields = __calendar(second)
        offset, dst, zone = __guess(year, fields)
        year, fields = __calendar(second + offset)
        [year, fields | dst << 38, offset, zone]
      end
    end

    # The offset, summer time and zone of a year that begins its month on the same weekday, and before 1916 of 1600.
    def __guess(year, fields)
      if year < 1916
        found = __local(-11_699_683_200) || __local(0)
      else
        mon = fields >> 22 & 15
        wday = __fields(__second(year % 400, mon << 22 | 1 << 17, 0))[1] >> 26 & 7
        like = mon == 2 && __leap?(year) ? LEAP_FEBRUARIES__[wday] : COMMON_YEARS__[mon - 1][wday]
        found = __local(__second(like, fields, 0))
      end
      return [0, 0, "UTC"] unless found

      [found[2], found[1] >> 38 & 1, found[3]]
    end

    # The nanosecond at which the local clock shows some fields.
    def __local_ns(year, fields, sub)
      found = __find(year, fields)
      return found * 1_000_000_000 + sub if found

      __search(year, fields) * 1_000_000_000 + sub
    end

    # The same without the system's help: try the days around it.
    def __search(year, fields)
      clock = fields & 0x3ffffff
      one = __epoch(year, fields)
      seen = __local_clock(one)
      order = year <=> seen[0]
      order = clock_order(clock, seen[1]) if order == 0
      if order == 0
        one -= 43200
        seen = __local_clock(one)
        order = 1
      end
      if order < 0
        two = one
        seen_two = seen
        one -= 86400
        seen = __local_clock(one)
      else
        two = one + 86400
        seen_two = __local_clock(two)
      end
      one += clock_gap(year, clock, seen)
      two += clock_gap(year, clock, seen_two)
      return one if one == two

      seen = __local_clock(one)
      return two if (seen[1] & 0x1ffff) != (clock & 0x1ffff)

      seen_two = __local_clock(two)
      return one if (seen_two[1] & 0x1ffff) != (clock & 0x1ffff)

      later = seen[2] < seen_two[2]
      (fields >> 38 & 3) == 0 ? (later ? one : two) : (later ? two : one)
    end

    private

    def clock_order(clock, fields)
      [22, 17, 12, 6, 0].each do |at|
        mask = at == 22 ? 15 : at < 12 ? 63 : 31
        order = (clock >> at & mask) <=> (fields >> at & mask)
        return order unless order == 0
      end
      0
    end

    def clock_gap(year, clock, seen)
      fields = seen[1]
      gap = (clock & 63) - (fields & 63) + ((clock >> 6 & 63) - (fields >> 6 & 63)) * 60 + ((clock >> 12 & 31) - (fields >> 12 & 31)) * 3600
      day = year <=> seen[0]
      day = (clock >> 22 & 15) <=> (fields >> 22 & 15) if day == 0
      day = (clock >> 17 & 31) <=> (fields >> 17 & 31) if day == 0
      gap + day * 86400
    end

    public

    # --- zones ---

    # Whether an argument for a zone is an object that knows how to change times.
    def __zone?(value) = !(value.nil? || Integer === value || String === value)

    # An offset in seconds from "+09:00" and its like or a number, :utc, or nil for any other text.
    def __offset(value)
      text = Time.__text(value)
      return __exact(value) unless text
      return nil unless text.encoding.ascii_compatible?

      s = text.b
      case s
      when "Z", /\Autc\z/i then :utc
      when /\A[A-I]\z/ then (s.ord - 64) * 3600
      when /\A[K-M]\z/ then (s.ord - 65) * 3600
      when /\A[N-Y]\z/ then (77 - s.ord) * 3600
      when /\A([+-])(\d\d)(?::([0-5]\d)(?::(\d\d))?|([0-5]\d)(\d\d)?)?\z/
        n = $2.to_i * 3600 + ($3 || $5).to_i * 60 + ($4 || $6).to_i
        n = -n if $1 == "-"
        n == 0 && $1 == "-" ? :utc : n
      end
    end

    def __bad_offset(value)
      if String === value
        raise ArgumentError, "string contains null byte" if value.b.include?("\0")

        value = value.b unless value.encoding.ascii_compatible?
      end
      raise ArgumentError, "\"+HH:MM\", \"-HH:MM\", \"UTC\" or \"A\"..\"I\",\"K\"..\"Z\" expected for utc_offset: #{value}"
    end

    # What a zone object is asked about: the time in UTC, without its fraction.
    def __tm_of(time)
      ns = time.__ns
      __tm.__make(ns - ns % 1_000_000_000, 1, 0, nil)
    end
  end

  def initialize(year = (now = true), mon = (str = year; nil), mday = nil, hour = nil, min = nil, sec = nil, zone = nil,
                 in: (none = true; nil), precision: 9)
    unless none
      other = {in:}[:in]
      if zone
        raise ArgumentError, "timezone argument given as positional and keyword arguments" if other
      else
        zone = other
      end
    end

    if now
      __renew
      @__ns = Time.__clock
      @__mode = 0
      __in_zone(zone) unless zone.nil?
      return self
    end

    if str && (text = Time.__text(str))
      __parse(text, zone, precision)
      return self
    end

    return self if zone.nil? && __begin_plain(year, mon, mday, hour, min, sec)

    year = Time.__year(year)
    mon = mon.nil? ? 1 : Time.__month(mon)
    mday = mday.nil? ? 1 : Time.__bits(mday, 5)
    hour = hour.nil? ? 0 : Time.__bits(hour, 5)
    min = min.nil? ? 0 : Time.__bits(min, 6)
    sec, sub = sec.nil? ? [0, 0] : Time.__seconds(sec)
    __begin(year, mon, mday, hour, min, sec, sub, zone)
    self
  end

  def initialize_copy(other)
    return self if equal?(other)

    raise FrozenError.__new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?
    raise TypeError, "initialize_copy should take same class object" unless other.class == self.class

    ns = other.__ns
    # `dup` has copied everything already.
    raise TypeError, "already initialized #{self.class}" unless @__ns.nil? || @__ns.equal?(ns)

    @__ns = ns
    __set(*other.__fields)
    self
  end

  def __renew
    raise FrozenError.__new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?
    raise TypeError, "already initialized #{self.class}" if @__ns
  end

  def __begin(year, mon, mday, hour, min, sec, sub, given)
    dst = 3
    zone = nil
    offset = nil
    if given == :dst then dst = 1
    elsif given == :std then dst = 0
    elsif Time.__zone?(given) then zone = given
    elsif !given.nil?
      offset = Time.__offset(given)
      zone = __find_zone(given) || Time.__bad_offset(given) unless offset
    end
    Time.__check(mon, mday, hour, min, sec)
    Time.__check_offset(offset) if offset && offset != :utc
    __renew

    fields = Time.__pack(mon, mday, hour, min, sec, 7, 0, dst)
    if zone
      @__ns = Time.__epoch(year, fields) * 1_000_000_000 + sub
      __set(*__day_after(year, fields), 0, nil, "")
      return if __from_zone(zone)

      offset = Time.__offset(zone)
      if offset.nil?
        zone = __find_zone(zone)
        Time.__bad_offset(given) unless zone && __from_zone(zone)
      end
    elsif offset == :utc
      @__ns = Time.__epoch(year, fields) * 1_000_000_000 + sub
      __set(*__day_after(year, fields & ~(3 << 38)), 1, 0, "")
      return
    end

    if offset
      offset = 0 if offset == :utc
      second = Integer === offset ? Time.__epoch(year, fields, offset) : Time.__epoch(year, fields) - offset
      @__ns = Time.__whole(second * 1_000_000_000 + sub)
      __set(nil, nil, 2, offset, nil)
    else
      @__ns = Time.__local_ns(year, fields, sub)
      __set(nil, nil, 0, nil, zone && @__zone)
      __fill
    end
  end

  # 24:00 is midnight of the next day.
  def __day_after(year, fields)
    return year, fields if fields >> 12 & 31 != 24

    year, midnight = Time.__calendar(Time.__epoch(year, fields))
    [year, midnight & 0x3ffffff | fields & (3 << 38) | 7 << 26]
  end

  def __parse(text, zone, precision)
    raise ArgumentError, "time string should have ASCII compatible encoding" unless text.encoding.ascii_compatible?

    digits = precision.nil? ? nil : Time.__long(precision)
    digits = nil if digits && digits < 0
    s = text.b
    space = /[ \t\n\v\f\r]/
    raise ArgumentError, "can't parse: #{text.inspect}" if s.match?(/\A[ \t\n\v\f\r]|[ \t\n\v\f\r]\z/)

    year = s[/\A[+-]?\d+/]
    raise ArgumentError, "can't parse: #{text.inspect}" unless year

    at = year.size
    count = year.delete("+-").size
    raise ArgumentError, "year must be 4 or more digits: #{s[at - count, count]}" if count < 4
    return __begin(year.to_i, 1, 1, 0, 0, 0, 0, zone) if at == s.size

    mon = mday = hour = min = sec = sub = nil
    two = lambda do |name, most|
      found = s[at + 1, 2]
      unless found.match?(/\A\d\d\z/) && !s[at + 3]&.match?(/\d/)
        after = s[at].match?(/[-:]/) ? " after `#{s[at]}'" : ""
        left = s.size - at - 1
        raise ArgumentError, "two digits #{name} is expected#{after}: #{s[at, (left > 10 ? 10 : left) + 1]}"
      end
      at += 3
      raise ArgumentError, "#{name} out of range" if found.to_i > most

      found.to_i
    end
    if s[at] == "-"
      mon = two.(:mon, 15)
      if s[at] == "-"
        mday = two.(:mday, 31)
        if (s[at] == " " || s[at] == "T") && s[at + 1]&.match?(/\d/)
          from = at + 1
          so_far = -> { s[from...at + 1] }
          hour = two.(:hour, 31)
          raise ArgumentError, "fraction hour is not supported: #{so_far.()}" if s[at] == "."
          raise ArgumentError, "missing min part: #{so_far.()}" if s[at] != ":"

          min = two.(:min, 63)
          raise ArgumentError, "fraction min is not supported: #{so_far.()}" if s[at] == "."
          raise ArgumentError, "missing sec part: #{so_far.()}" if s[at] != ":"

          sec = two.(:sec, 63)
          if s[at] == "."
            at += 1
            all = s[at..][/\A\d*/]
            part = digits ? all[0, digits] : all
            if part.empty?
              rest = text.byteslice(at..)[0]
              raise ArgumentError, "subsecond expected after dot: #{s[from...at]}#{rest&.valid_encoding? ? rest.b : ""}"
            end
            sub = Time.__whole(Rational(part.to_i * 1_000_000_000, 10**part.size))
            at += all.size
          end
        end
      end
    end

    at += 1 while s[at]&.match?(space)
    name = s[at..][/\A[^ \t\n\v\f\r]*/]
    from = at
    at += name.size
    at += 1 while s[at]&.match?(space)
    raise ArgumentError, "can't parse at: #{text.byteslice(at..)}" if at < s.size

    if !name.empty?
      zone = text.byteslice(from, name.size)
    elsif !hour
      raise ArgumentError, "no time information"
    end
    __begin(year.to_i, mon || 1, mday || 1, hour || 0, min || 0, sec || 0, sub || 0, zone)
  end

  # --- zones ---

  def __find_zone(zone)
    self.class.__send__(:find_timezone, zone) if Numeric.__can?(self.class, :find_timezone)
  end

  # Take a zone object's word for what its clocks show now. False when it has none.
  def __to_zone(zone)
    return false unless Time.__zone?(zone) && Numeric.__can?(zone, :utc_to_local)

    second, sub = @__ns.divmod(1_000_000_000)
    tm = Time.__tm_of(self)
    local = zone.__send__(:utc_to_local, tm)
    if Time.__time?(local)
      ns = local.__ns
      local.__settle
      year, fields, mode, offset = local.__fields
      shown = Time.__whole(Rational(ns, 1_000_000_000))
      shown += offset if mode == 2
    elsif Integer === local
      shown = local
      year, fields = Time.__calendar(local)
    else
      ask = defined?(Struct) && Struct === local ? local.method(:[]) : ->(name) { local.__send__(name) }
      year = Time.__year(ask.(:year))
      mon = Time.__month(ask.(:mon))
      mday = Time.__bits(ask.(:mday), 5)
      hour = Time.__bits(ask.(:hour), 5)
      min = Time.__bits(ask.(:min), 6)
      sec, = Time.__seconds(ask.(:sec))
      dst = ask.(:isdst) ? 1 : 0
      shown = Integer(ask.(:to_i))
      Time.__check(mon, mday, hour, min, sec)
      before = @__tm || 0
      fields = Time.__pack(mon, mday, hour, min, sec, before >> 26 & 7, before >> 29 & 511, dst)
    end
    offset = Time.__check_offset(Time.__whole(shown - second))
    __set(year, fields & ~(3 << 38), 0, offset, zone)
    __set(year, fields & ~(3 << 38) | __zone_dst(zone, tm), 0, offset, zone)
    true
  end

  # The fields are on the zone's clock: find the second that is. False when the zone can't tell.
  def __from_zone(zone)
    return false unless Numeric.__can?(zone, :local_to_utc)

    second, sub = @__ns.divmod(1_000_000_000)
    tm = Time.__tm_of(self)
    utc = zone.__send__(:local_to_utc, tm)
    if Time.__time?(utc)
      utc.__gmtime
      found = Time.__whole(Rational(utc.__ns, 1_000_000_000))
    else
      found = Integer(defined?(Struct) && Struct === utc ? utc[:to_i] : utc.__send__(:to_i))
    end
    offset = Time.__check_offset(Time.__whole(second - found))
    @__ns = Time.__whole(found * 1_000_000_000 + sub)
    year, fields = @__year, @__tm
    __set(year, fields & ~(3 << 38), 0, offset, zone)
    __set(year, fields & ~(3 << 38) | __zone_dst(zone, tm), 0, offset, zone)
    true
  end

  def __zone_dst(zone, tm) = Numeric.__can?(zone, :dst?) && zone.__send__(:dst?, tm) ? 1 << 38 : 0

  def __in_zone(zone)
    return self if __to_zone(zone)

    offset = Time.__offset(zone)
    if offset.nil?
      found = __find_zone(zone)
      Time.__bad_offset(zone) unless found && __to_zone(found)
      return self
    end
    return __gmtime if offset == :utc

    __at_offset(Time.__check_offset(offset))
  end

  def __at_offset(offset)
    @__mode = 2
    __set(nil, nil, 2, offset, nil)
    self
  end

  def __localtime
    if __mode == 0
      @__tm || __fill
      return self
    end

    # Assigning is what raises for a frozen time.
    @__mode = 0
    zone = @__zone
    return self if __to_zone(zone)

    __set(nil, nil, 0, nil, nil)
    __fill
    self
  end

  def __gmtime
    return self if __mode == 1

    @__mode = 1
    __set(nil, nil, 1, 0, UTC__)
    self
  end

  # The fields where src/time.blood leaves them: far away, in fractions, and with zone objects.
  def __work_out
    case __mode
    when 0
      return @__tm if __to_zone(@__zone)

      year, fields, offset, zone = Time.__local_clock(@__ns.div(1_000_000_000))
      __set(year, fields, 0, offset, zone)
    when 1
      __set(*Time.__calendar(@__ns.div(1_000_000_000)), 1, 0, @__zone)
    else
      __set(*Time.__calendar((@__ns + @__off * 1_000_000_000).div(1_000_000_000)), 2, @__off, @__zone)
    end
  end

  # The fields with the weekday and the day of the year among them.
  def __whole
    return @__tm if __to_zone(@__zone)

    __set(nil, nil, @__mode, @__off, @__zone)
    __fill
  end

  def __ns = @__ns || raise(TypeError, "uninitialized #{self.class}")
  def __mode = @__mode || raise(TypeError, "uninitialized #{self.class}")
  def __place = [__mode, @__off, @__zone]
  def __settle = @__tm || __fill
  def __fields = [@__year, @__tm, __mode, @__off, @__zone]
  def __digits(count) = ((@__ns % 1_000_000_000) * 10**count).div(1_000_000_000)

  def __zone_name
    @__tm || __fill
    zone = @__zone
    return zone if zone.nil?

    name = Time.__text(zone)
    return name if name

    tm = Time.__tm_of(self)
    name = if Numeric.__can?(zone, :abbr) then zone.__send__(:abbr, tm)
           elsif Numeric.__can?(zone, :period_for_utc) then zone.__send__(:period_for_utc, tm).abbreviation
           elsif Numeric.__can?(zone, :strftime) then zone.__send__(:strftime, "%Z", tm)
           elsif Numeric.__can?(zone, :name) then zone.__send__(:name)
           end
    "#{name}"
  end

  # --- reading ---

  def to_i = __ns.div(1_000_000_000)
  alias tv_sec to_i

  def to_f
    ns = __ns
    return Rational(ns, 1_000_000_000).to_f if Rational === ns

    ns.fdiv(1_000_000_000)
  end

  def to_r = Rational(__ns, 1_000_000_000)
  def usec = (__ns % 1_000_000_000).div(1000)
  alias tv_usec usec
  def nsec = (__ns % 1_000_000_000).to_i
  alias tv_nsec nsec
  def subsec = Time.__whole(Rational(__ns % 1_000_000_000, 1_000_000_000))

  def year
    @__tm || __fill
    @__year
  end

  def mon = (@__tm || __fill) >> 22 & 15
  alias month mon
  def mday = (@__tm || __fill) >> 17 & 31
  alias day mday
  def hour = (@__tm || __fill) >> 12 & 31
  def min = (@__tm || __fill) >> 6 & 63
  def sec = (@__tm || __fill) & 63

  def wday
    day = (@__tm || __fill) >> 26 & 7
    day == 7 ? __whole >> 26 & 7 : day
  end

  def yday
    day = (@__tm || __fill) >> 29 & 511
    day == 0 ? __whole >> 29 & 511 : day
  end

  def sunday? = __wday == 0
  def monday? = __wday == 1
  def tuesday? = __wday == 2
  def wednesday? = __wday == 3
  def thursday? = __wday == 4
  def friday? = __wday == 5
  def saturday? = __wday == 6

  def isdst
    dst = (@__tm || __fill) >> 38 & 3
    raise "isdst is not set yet" if dst == 3

    dst == 1
  end
  alias dst? isdst

  def zone
    @__tm || __fill
    return UTC__.dup if @__mode == 1

    String === @__zone ? @__zone.dup : @__zone
  end

  def utc_offset
    return 0 if __mode == 1

    @__tm || __fill
    @__off
  end
  alias gmtoff utc_offset
  alias gmt_offset utc_offset

  def utc? = __mode == 1
  alias gmt? utc?

  def to_a
    __whole if __yday == 0
    [__sec, __min, __hour, __mday, __mon, __year, __wday, __yday, __isdst, __zone]
  end

  def deconstruct_keys(keys)
    __yday
    if keys.nil?
      return { year: __year, month: __mon, day: __mday, yday: __yday, wday: __wday, hour: __hour, min: __min, sec: __sec, subsec: __subsec,
               dst: __isdst, zone: __zone }
    end
    raise TypeError, "wrong argument type #{Time.__class_of(keys)} (expected Array or nil)" unless Array === keys

    found = {}
    keys.__each do |key|
      case key
      when :year then found[key] = __year
      when :month then found[key] = __mon
      when :day then found[key] = __mday
      when :yday then found[key] = __yday
      when :wday then found[key] = __wday
      when :hour then found[key] = __hour
      when :min then found[key] = __min
      when :sec then found[key] = __sec
      when :subsec then found[key] = __subsec
      when :dst then found[key] = __isdst
      when :zone then found[key] = __zone
      end
    end
    found
  end

  # --- comparing ---

  def <=>(other)
    ns = __ns
    return ns <=> other.__ns if Time.__time?(other)

    __turned(other)
  end

  def eql?(other)
    ns = __ns
    Time.__time?(other) && ns == other.__ns
  end

  def hash = __ns.hash

  # --- arithmetic ---

  def __moved(ns, by = Time) = by.__make(Time.__whole(ns), *__place)

  def +(other)
    ns = __ns
    raise TypeError, "time + time?" if Time.__time?(other)

    __moved(ns + Time.__nanos(Time.__exact(other)))
  end

  def -(other)
    ns = __ns
    unless Time.__time?(other)
      return __moved(ns - Time.__nanos(Time.__exact(other)))
    end

    gap = Time.__whole(ns - other.__ns)
    Rational === gap ? Rational(gap, 1_000_000_000).to_f : gap.fdiv(1_000_000_000.0)
  end

  # The nanoseconds past the last multiple of a unit, and the unit.
  def __past(digits)
    unit = 1_000_000_000
    unless digits.nil?
      digits = Time.__long(digits)
      raise ArgumentError, "negative ndigits given" if digits < 0

      unit = digits <= 9 ? 10**(9 - digits) : Rational(1, 10**(digits - 9))
    end
    [__ns % unit, unit]
  end

  def round(digits = nil)
    past, unit = __past(digits)
    __moved(past * 2 < unit ? @__ns - past : @__ns + unit - past)
  end

  def floor(digits = nil)
    past, = __past(digits)
    __moved(@__ns - past)
  end

  def ceil(digits = nil)
    past, unit = __past(digits)
    __moved(past == 0 ? @__ns : @__ns + unit - past)
  end

  # --- other zones ---

  def localtime(zone = nil)
    __ns
    zone.nil? ? __localtime : __in_zone(zone)
  end

  def gmtime
    __ns
    __gmtime
  end
  alias utc gmtime

  def __twin
    twin = Kernel.instance_method(:class).bind_call(self).__make(__ns, *__place)
    twin.__set(*__fields)
    twin
  end

  def getlocal(zone = nil)
    __ns
    return __twin.__localtime if zone.nil?

    twin = __twin
    return twin if Time.__zone?(zone) && twin.__to_zone(zone)

    offset = Time.__offset(zone)
    if offset.nil?
      found = __find_zone(zone)
      Time.__bad_offset(zone) unless found && twin.__to_zone(found)
      return twin
    end
    return twin.__gmtime if offset == :utc

    twin.__at_offset(Time.__check_offset(offset))
  end

  def getgm = __twin.__gmtime
  alias getutc getgm

  # --- writing ---

  def strftime(format)
    __ns
    format = Time.__str(format)
    if format.empty?
      warn("strftime called with empty format string", uplevel: 0) if $VERBOSE
      return format.dup.clear
    end
    __strftime(format, true)
  end

  def ctime = __strftime(CTIME__, false)
  alias asctime ctime

  def to_s = __strftime(__mode == 1 ? IN_UTC__ : IN_ZONE__, false)

  def inspect
    ns = __ns
    text = __strftime(PLAIN__, false)
    sub = ns % 1_000_000_000
    if Rational === sub
      text << " " << Rational(sub, 1_000_000_000).to_s
    elsif sub != 0
      text << "." << sub.to_s.rjust(9, "0").sub(/0+\z/, "")
    end
    return text << " UTC" if @__mode == 1

    offset = @__off.round
    sign = offset < 0 ? "-" : "+"
    offset = offset.abs
    text << " " << sign << (offset / 3600).to_s.rjust(2, "0") << (offset / 60 % 60).to_s.rjust(2, "0")
    text << (offset % 60).to_s.rjust(2, "0") if offset % 60 != 0
    text
  end

  # --- Marshal ---

  private

  def _dump(limit = nil)
    ns = __ns
    year, fields = Time.__calendar(ns.div(1_000_000_000))
    beyond = year > 67435 ? year - 67435 : year < 1900 ? 1900 - year : nil
    kept = year.clamp(1900, 67435)
    sub = ns % 1_000_000_000
    usec, nano = sub.divmod(1000)
    nano = Time.__whole(nano)
    high = 1 << 31 | (@__mode == 1 ? 1 : 0) << 30 | kept - 1900 << 14 | (fields >> 22 & 15) - 1 << 10 | (fields >> 17 & 31) << 5 | fields >> 12 & 31
    low = (fields >> 6 & 63) << 26 | (fields & 63) << 20 | usec
    bytes = [high, low].flat_map { |n| [n & 255, n >> 8 & 255, n >> 16 & 255, n >> 24] }
    if beyond
      size = (beyond.bit_length + 7) / 8
      bytes.concat(Time.__marshal_long(size))
      size.times { |i| bytes << (beyond >> 8 * i & 255) }
    end
    text = "".b
    bytes.each { |b| text << b }
    instance_variables.each { |name| text.instance_variable_set(name, instance_variable_get(name)) }

    if nano != 0
      Time.__note(text, :nano_num, nano.numerator)
      Time.__note(text, :nano_den, nano.denominator)
    end
    whole = nano.floor
    if whole != 0
      digits = "".b << (whole / 100 << 4 | whole / 10 % 10)
      digits << (whole % 10 << 4) if whole % 10 != 0
      Time.__note(text, :submicro, digits)
    end
    Time.__note(text, :offset, Time.__whole(utc_offset)) unless @__mode == 1
    zone = @__zone
    zone = zone.name if Time.__zone?(zone)
    Time.__note(text, :zone, zone)
    text
  end

  class << self
    private

    def _load(text)
      time = __alloc
      time.__load(text)
      time
    end

    public

    # A length as Marshal writes one.
    def __marshal_long(n)
      return [0] if n == 0
      return [n + 5] if n < 123

      bytes = []
      while n > 0
        bytes << (n & 255)
        n >>= 8
      end
      [bytes.size, *bytes]
    end
  end

  public

  def __load(text)
    nano_num = Time.__note_off(text, :nano_num)
    nano_den = Time.__note_off(text, :nano_den)
    submicro = Time.__note_off(text, :submicro)
    offset = Time.__note_off(text, :offset)
    unless offset.nil?
      begin
        Time.__check_offset(offset)
      rescue StandardError
        offset = nil
      end
    end
    zone = Time.__note_off(text, :zone)
    zone = nil unless zone.nil? || String === zone && !zone.include?("\0")
    year = Time.__note_off(text, :year)
    text.instance_variables.each { |name| instance_variable_set(name, text.instance_variable_get(name)) }

    text = Time.__str(text)
    bytes = text.bytes
    raise TypeError, "marshaled time format differ" if bytes.size < 8

    high = bytes[0] | bytes[1] << 8 | bytes[2] << 16 | bytes[3] << 24
    low = bytes[4] | bytes[5] << 8 | bytes[6] << 16 | bytes[7] << 24
    utc = false
    if high[31] == 0
      offset = nil
      ns = high * 1_000_000_000 + low * 1000
    else
      utc = high[30] == 1
      year = (high >> 14 & 0xffff) + 1900 if year.nil?
      if bytes.size > 8
        size = bytes[8]
        at = 9
        if size.__between?(1, 4)
          count = size
          size = 0
          count.times { |i| size |= (bytes[at + i] || raise(TypeError, "marshaled time format differ")) << 8 * i }
          at += count
        elsif size > 127 then size = -1
        elsif size > 0 then size -= 5
        end
        raise TypeError, "marshaled time format differ" if size < 0 || size > bytes.size - at

        beyond = 0
        size.times { |i| beyond |= bytes[at + i] << 8 * i }
        year = year == 1900 ? year - beyond : year + beyond
      end
      mon = high >> 10 & 15
      if mon >= 12
        mon -= 12
        year += 1
      end
      fields = Time.__pack(mon + 1, high >> 5 & 31, high & 31, low >> 26 & 63, low >> 20 & 63, 0, 0, 0)
      ns = Time.__epoch(year, fields) * 1_000_000_000 + (low & 0xfffff) * 1000
      if !nano_num.nil?
        ns += Time.__whole(Time.__exact(nano_num).quo(Time.__exact(nano_den)))
      elsif !submicro.nil?
        ns += __submicro_of(Time.__str(submicro).bytes)
      end
    end
    __renew
    @__ns = Time.__whole(ns)
    __set(nil, nil, utc ? 1 : 0, utc ? 0 : nil, nil)
    unless utc || offset.nil?
      __at_offset(Time.__exact(offset))
      __fill
    end
    return if zone.nil?

    begin
      found = __find_zone(zone)
    rescue StandardError
      found = nil
    end
    zone = found unless found.nil?
    __set(@__year, @__tm, @__mode, @__off, zone)
    __to_zone(zone)
  end

  private

  # Ruby 1.9.1 wrote the digits after the microseconds two to a byte.
  def __submicro_of(bytes)
    ns = 0
    [100, 10, 1].each_with_index do |weight, i|
      byte = bytes[i / 2] or break
      digit = i.even? ? byte >> 4 : byte & 15
      break if digit >= 10

      ns += digit * weight
    end
    ns
  end
end

Time.__lend(:sec, :min, :hour, :mday, :day, :mon, :month, :year, :isdst, :dst?, :zone, :gmtoff, :gmt_offset, :utc_offset,
            :utc?, :gmt?, :to_s, :inspect, :to_a, :tv_sec, :tv_usec, :usec, :tv_nsec, :nsec, :subsec, :to_i, :to_f, :to_r,
            :wday, :yday, :__fill, :__set, :__strftime, :__ns, :__mode, :__place, :__settle, :__fields, :__moved, :__twin, :__work_out,
            :__whole, :__to_zone, :__zone_name, :__digits, :__gmtime, :__renew)

# What zone objects are given: like a Time in UTC, but its zone is not known.
Time.__tm.class_eval do
  def self.from_time(time) = Time.__tm_of(time)

  def initialize(*args)
    raise ArgumentError, "wrong number of arguments (given #{args.size}, expected 1..7)" unless args.size.__between?(1, 7)

    year, fields, sub = Time.__given(args.first(6))
    @__ns = Time.__epoch(year, fields) * 1_000_000_000 + sub
    __set(nil, nil, 1, 0, "")
  end

  def +(other) = __moved(__ns + Time.__nanos(Time.__exact(other)), self.class)
  def -(other) = __moved(__ns - Time.__nanos(Time.__exact(other)), self.class)
  def utc = Time.__make(__ns, *__place)
  alias_method :to_time, :utc
  undef_method :wday, :yday
end

module Process
  CLOCK_REALTIME = 0
  CLOCK_MONOTONIC = 1
  CLOCK_PROCESS_CPUTIME_ID = 2
  CLOCK_THREAD_CPUTIME_ID = 3
  CLOCK_MONOTONIC_RAW = 4
  CLOCK_REALTIME_COARSE = 5
  CLOCK_MONOTONIC_COARSE = 6
  CLOCK_BOOTTIME = 7
  CLOCK_REALTIME_ALARM = 8
  CLOCK_BOOTTIME_ALARM = 9
  CLOCK_TAI = 11

  class << self
    def clock_gettime(clock, unit = nil)
      case clock
      when :GETTIMEOFDAY_BASED_CLOCK_REALTIME
        now = Time.__clock
        __in_unit(now - now % 1000, 1_000_000_000, unit)
      when :TIME_BASED_CLOCK_REALTIME then __in_unit(Time.__clock / 1_000_000_000 * 1_000_000_000, 1_000_000_000, unit)
      when :TIMES_BASED_CLOCK_MONOTONIC then __in_unit(__clock(2, nil), 100, unit)
      when :GETRUSAGE_BASED_CLOCK_PROCESS_CPUTIME_ID then __in_unit(__clock(4, nil) * 1000, 1_000_000_000, unit)
      when :TIMES_BASED_CLOCK_PROCESS_CPUTIME_ID then __in_unit(__clock(3, nil), 100, unit)
      when :CLOCK_BASED_CLOCK_PROCESS_CPUTIME_ID then __in_unit(__clock(5, nil), 1_000_000, unit)
      else
        seconds, nanos = __ask_clock(0, clock, "gettime")
        __in_unit(seconds * 1_000_000_000 + nanos, 1_000_000_000, unit)
      end
    end

    def clock_getres(clock, unit = nil)
      ticks, per = case clock
                   when :GETTIMEOFDAY_BASED_CLOCK_REALTIME, :GETRUSAGE_BASED_CLOCK_PROCESS_CPUTIME_ID then [1000, 1_000_000_000]
                   when :TIME_BASED_CLOCK_REALTIME then [1_000_000_000, 1_000_000_000]
                   when :TIMES_BASED_CLOCK_MONOTONIC, :TIMES_BASED_CLOCK_PROCESS_CPUTIME_ID then [1, 100]
                   when :CLOCK_BASED_CLOCK_PROCESS_CPUTIME_ID then [1, 1_000_000]
                   else
                     seconds, nanos = __ask_clock(1, clock, "getres")
                     [seconds * 1_000_000_000 + nanos, 1_000_000_000]
                   end
      unit == :hertz ? per.to_f / ticks : __in_unit(ticks, per, unit)
    end

    def __ask_clock(how, clock, call)
      unless Symbol === clock
        found = __clock(how, clock)
      end
      found || raise(Errno::EINVAL, "clock_#{call}(#{clock.inspect})")
    end

    # Ticks of which there are `per` in a second. The fractions are cancelled first, as CRuby does, for the same rounding.
    def __in_unit(ticks, per, unit)
      times = case unit
              when nil, :float_second, :second then 1
              when :float_millisecond, :millisecond then 1_000
              when :float_microsecond, :microsecond then 1_000_000
              when :nanosecond then 1_000_000_000
              else raise ArgumentError, "unexpected unit: #{unit}"
              end
      shared = times.gcd(per)
      times /= shared
      per /= shared
      case unit
      when nil, :float_second, :float_millisecond, :float_microsecond then ticks.to_f * times / per
      else ticks * times / per
      end
    end
  end
end
