module Bor
  # A regular expression as a small program for the matcher in runtime/facts.blood, which only says whether the
  # pattern is found. The matcher runs on ASCII text alone (anything else is Rails' to decide), so every set of
  # characters is 128 bits. What cannot be matched that way (back references, possessive and atomic groups, Unicode
  # classes) is refused here.
  class Rx
    WORD = (("a".."z").to_a + ("A".."Z").to_a + ("0".."9").to_a + ["_"]).sum { 1 << _1.ord }
    DIGIT = ("0".."9").sum { 1 << _1.ord }
    SPACE = [9, 10, 11, 12, 13, 32].sum { 1 << _1 }
    HEX = (("0".."9").to_a + ("a".."f").to_a + ("A".."F").to_a).sum { 1 << _1.ord }
    ALL = (1 << 128) - 1
    POSIX = { "alpha" => (("a".."z").to_a + ("A".."Z").to_a).sum { 1 << _1.ord }, "digit" => DIGIT, "alnum" => WORD & ~(1 << 95), "upper" => ("A".."Z").sum { 1 << _1.ord },
              "lower" => ("a".."z").sum { 1 << _1.ord }, "space" => SPACE, "xdigit" => HEX, "word" => WORD, "blank" => (1 << 9) | (1 << 32),
              "cntrl" => (0..31).sum { 1 << _1 } | (1 << 127), "graph" => (33..126).sum { 1 << _1 }, "print" => (32..126).sum { 1 << _1 },
              "punct" => (33..126).reject { (WORD >> _1) & 1 == 1 }.sum { 1 << _1 } }
    ESCAPES = { "n" => 10, "t" => 9, "r" => 13, "f" => 12, "v" => 11, "a" => 7, "e" => 27, "0" => 0 }
    ASSERTS = { "A" => 1, "z" => 2, "Z" => 3, "b" => 6, "B" => 7 }
    LIMIT = 12_000
    # With groups the program may be longer: its jumps are two bytes wide.
    LONG = 60_000

    def self.compile(re) = new(re).program
    # With groups: a program for the matcher in runtime/ruby.blood, which tells where the pattern and each of its groups
    # were found. \u0001 and a digit in the source stand for a text that is given when the program runs.
    def self.groups(re) = new(re, true).then { |x| [x.program, x.count, x.names] }
    attr_reader :count, :names

    # A part written with /x and put into another pattern stands there as (?x-mi:...): the same part without the
    # spaces and notes that /x lets it have, as a plain group. Checked on a handful of texts before it is believed.
    def self.plain_parts(re)
      src = re.source
      whole = re.options & Regexp::EXTENDED != 0
      return re unless src.include?("(?x-mi:") || whole
      out = +""
      i = 0
      ext = [whole]
      cls = 0
      while i < src.size
        c = src[i]
        if c == "\\" then out << src[i, 2]; i += 2; next end
        if cls.positive?
          cls += 1 if c == "["
          cls -= 1 if c == "]"
          out << c; i += 1; next
        end
        if c == "[" then cls = 1; out << c; i += 1; next end
        if src[i, 7] == "(?x-mi:" then ext << true; out << "(?:"; i += 7; next end
        if c == "(" then ext << ext.last; out << c; i += 1; next end
        if c == ")" then ext.pop; out << c; i += 1; next end
        if ext.last && c.match?(/\s/) then i += 1; next end
        if ext.last && c == "#" then i += 1 while i < src.size && src[i] != "\n"; next end
        out << c; i += 1
      end
      made = Regexp.new(out, re.options & ~Regexp::EXTENDED)
      probes = ["", "0", "1.2.3.4", "255.255.255.255", "256.1.1.1", "01.2.3.4", "1.2.3", "::", "::1", "fe80::1", "1:2:3:4:5:6:7:8", "1:2:3:4:5:6:1.2.3.4", "::ffff:1.2.3.4", "g::1", "1::2::3", " 1.2.3.4", "1.2.3.4 ", "a b", "#", "x#y", "12345::", "1:2:3:4:5:6:7", "fe80::1%eth0"]
      raise Unsupported.new("the pattern #{re.inspect}: a part written with /x that is not plain") unless probes.all? { |t| re.match(t)&.to_a == made.match(t)&.to_a }
      made
    end
    def initialize(re, groups = false)
      re = self.class.plain_parts(re)
      @re, @s, @i = re, re.source, 0
      @groups, @count, @names = groups, 0, {}
      @named = groups && re.names.any?
      @ext = re.options & Regexp::EXTENDED != 0
      no("the x option") if @ext && !groups
      no("characters that are not ASCII") unless @s.ascii_only? || groups
      @fold = re.options & Regexp::IGNORECASE != 0
      @all = all
      @dot = re.options & Regexp::MULTILINE != 0 ? all : all & ~(1 << 10)
    end
    def no(what) = raise(Unsupported.new("the pattern #{@re.inspect}: #{what}"))

    # The program in hexadecimal, so that it can stand among the program's texts.
    def program
      tree = alt
      no("an unmatched )") if @i < @s.size
      @out = @groups ? [@count | (@plain_only ? 128 : 0)] : []
      no("more than 100 groups") if @count > 100
      # Without regard to case, a few letters past ASCII are the same as ASCII ones (the Kelvin sign and k) or as two
      # of them (ß and ss): a text with one of those is Rails' to read.
      @out << 14 if @groups && (@fold || @any_fold)
      emit(tree)
      @out << 0
      # The tables of ranges stand after the program: how many, then three bytes for each first and last character.
      (@tables || {}).each_value do |re, asked|
        asked.each { patch(_1, here) }
        ranges = Rx.ranges_of(re)
        no("a class of more than 5000 ranges") if ranges.size > 5000
        @out.push(ranges.size & 255, ranges.size >> 8)
        ranges.each { |a, z| @out.push(a >> 16, (a >> 8) & 255, a & 255, z >> 16, (z >> 8) & 255, z & 255) }
      end
      no("it is too long") if @out.size > (@groups ? LONG : LIMIT)
      @out.pack("C*").unpack1("H*")
    end

    private

    # Every character. With groups the 129th place stands for any character that is not ASCII: such a pattern reads
    # UTF-8, where `.` and [^x] take a whole character of another script and \w, \d, \s take none, as in Ruby.
    def all = @groups ? (1 << 129) - 1 : ALL

    def peek = @s[@i]
    def take = @s[@i].tap { @i += 1 }
    def fold(set)
      return set unless @fold
      ("a".."z").each { |c| lo, up = 1 << c.ord, 1 << c.upcase.ord; set |= lo | up if set & (lo | up) != 0 }
      set
    end

    def alt
      list = [cat]
      while peek == "|" do take; list << cat end
      list.size == 1 ? list[0] : [:alt, list]
    end
    def cat
      list = []
      loop do
        blanks
        break unless @i < @s.size && peek != "|" && peek != ")"
        list << piece
      end
      [:cat, list]
    end
    # With the x option, spaces and comments in the pattern mean nothing.
    def blanks
      return unless @ext
      loop do
        if peek&.match?(/\s/) then take
        elsif peek == "#" then take while @i < @s.size && peek != "\n"
        else break end
      end
    end
    def piece
      a = atom
      loop do
        min, max = case peek
                   when "*" then take; [0, nil]
                   when "+" then take; [1, nil]
                   when "?" then take; [0, 1]
                   when "{"
                     m = @s[@i..].match(/\A\{(\d*)(,(\d*))?\}/)
                     break unless m && (m[1] != "" || m[3].to_s != "")
                     @i += m[0].size
                     [m[1].to_i, m[2] ? (m[3] == "" ? nil : m[3].to_i) : m[1].to_i]
                   else break
                   end
        no("a repeat of something that takes no character") if a[0] == :assert || a[0] == :look || a[0] == :ahead || a[0] == :behind
        no("a repeat of a text that is given later") if a[0] == :slot
        # X*+ keeps what it took: nothing inside it is tried another way afterwards.
        own = peek == "+"
        no("a possessive repeat") if own && !@groups
        take if own
        lazy = peek == "?" # lazy or greedy finds the same texts, but not the same groups
        take if lazy
        no("a repeat of more than 64") if (max || min) > 64
        a = [:rep, a, min, max, lazy]
        a = [:atomic, a] if own
      end
      a
    end
    def atom
      c = take
      case c
      when "(" then group
      when "[" then klass
      when "." then [:set, @dot]
      when "^" then [:assert, 4]
      when "$" then [:assert, 5]
      when "\\" then escape
      when "\u0001" then @groups ? [:slot, take.to_i] : no("a text that is given later")
      else c.ord > 127 ? wide([c]) : [:set, fold(1 << c.ord)]
      end
    end

    # ---------- letters past ASCII ----------

    # Letters that, without regard to case, are the same as several letters or as an ASCII one.
    SEVERAL = /[\u00df\u0130\u0149\u017f\u01f0\u0390\u03b0\u0587\u1e96-\u1e9e\u1f50-\u1ffc\u212a\u212b\ufb00-\ufb17]/
    # The characters a form of unicode_normalize changes, or that may join to the one before them (marks, and the
    # parts of Korean syllables): as ranges, six hexadecimal digits for each end.
    def self.changed_by(form)
      (@changed_by ||= {})[form] ||= begin
        marks = Regexp.new("\\p{M}", timeout: 120)
        hit = ->(u) { c = [u].pack("U"); c.unicode_normalize(form) != c || c.match?(marks) || (0x1100..0x11FF).cover?(u) || (0xA960..0xA97F).cover?(u) || (0xD7B0..0xD7FF).cover?(u) }
        us = ((0x80..0xD7FF).to_a + (0xE000..0x10FFFF).to_a).select(&hit)
        us.slice_when { |a, b| b != a + 1 }.map { format("%06x%06x", _1.first, _1.last) }.join
      end
    end
    # Every character a pattern of one character takes, as ranges.
    def self.ranges_of(re) = (@ranges_of ||= {})[re] ||= every_char.scan(re).each { raise Unsupported.new("the pattern #{re.inspect}: more than one character at a time") unless _1.size == 1 }.map(&:ord).slice_when { |a, b| b != a + 1 }.map { [_1.first, _1.last] }
    def self.every_char = @every_char ||= ((0..0xD7FF).to_a + (0xE000..0x10FFFF).to_a).pack("U*")
    # The characters a letter stands for without regard to case, as Ruby itself finds them among all there are.
    def variants(c)
      return [c] unless @fold
      no("#{c}, which without regard to case is more than one letter") if c.match?(SEVERAL)
      (@@variants ||= {})[c] ||= Rx.every_char.scan(Regexp.new(Regexp.escape(c), Regexp::IGNORECASE, timeout: 120)).uniq.each { no("#{c} without regard to case") unless _1.size == 1 }
    end
    # One of these characters: each as its bytes, the ASCII ones among them as a set.
    def wide(chars, set = 0)
      all = chars.flat_map { variants(_1) }.uniq
      set |= all.select(&:ascii_only?).sum { 1 << _1.ord }
      list = all.reject(&:ascii_only?).map { [:bytes, _1.bytes] }
      list.unshift([:set, set]) if set != 0
      list.size == 1 ? list[0] : [:alt, list]
    end
    # How many characters a piece takes, when that is always the same.
    def width(n)
      case n[0]
      when :set, :bytes, :table then 1
      when :assert, :look, :ahead, :behind then 0
      when :cat then n[1].sum { width(_1) || (return nil) }
      when :alt then ws = n[1].map { width(_1) }; ws.uniq.size == 1 ? ws[0] : nil
      when :rep then n[2] == n[3] && (w = width(n[1])) ? w * n[2] : nil
      when :atomic then width(n[1])
      end
    end
    # A look behind: each way it may read must be of one length, as Ruby asks too. Several ways of different lengths
    # are several looks.
    def behind(neg, inner)
      ways = inner[0] == :alt ? inner[1] : [inner]
      looks = ways.map do |w|
        k = width(w) or no("a look behind of no fixed length")
        no("a look behind of more than 60 characters") if k > 60
        k.zero? ? (neg ? [:ahead, 1, w] : w) : [:behind, neg ? 1 : 0, k, w]
      end
      looks.size == 1 ? looks[0] : neg ? [:cat, looks] : [:alt, looks]
    end

    def group
      look = nil
      capture = @groups && !@named
      if peek == "?"
        take
        capture = false
        case
        when @s[@i, 1] == ":" then take
        when @s[@i, 2] == "<=" then @i += 2; look = 0
        when @s[@i, 2] == "<!" then @i += 2; look = 1
        when @s[@i, 1] == "=" then take; look = 2
        when @s[@i, 1] == "!" then take; look = 3
        when @s[@i, 1] == ">" && @groups then take; atomic = true
        when (m = @s[@i..].match(/\A(<[\w-]+>|'[\w-]+')/)) then @i += m[0].size; capture = @groups; name = m[0][1..-2]
        when @s[@i, 1] == "#" then @i = (@s.index(")", @i) || no("an unmatched (")) + 1; return [:cat, []]
        when (m = @s[@i..].match(/\A([imx]*)(?:-([imx]*))?:/))
          # (?i-mx:...), as Regexp.union writes each pattern it joins: the options hold inside the group only.
          @i += m[0].size
          on, off = m[1], m[2].to_s
          no("the x option inside a group") if on.include?("x")
          was = [@fold, @dot, @ext]
          @fold = true if on.include?("i")
          @fold = false if off.include?("i")
          @dot = @all if on.include?("m")
          @dot = @all & ~(1 << 10) if off.include?("m")
          @ext = false if off.include?("x")
          @own_options = true
          @any_fold ||= @fold
          inner = alt
          no("an unmatched (") unless take == ")"
          @fold, @dot, @ext = was
          return inner
        else no("a group that starts with (?#{@s[@i, 2]}")
        end
      end
      if capture
        at = @count += 1
        @names[name] = at if name
      end
      before = @count
      inner = alt
      no("an unmatched (") unless take == ")"
      (@defs ||= {})[name] = inner if name
      return [:atomic, inner] if atomic
      return [:group, at, inner] if capture
      return inner unless look
      # A look ahead may be of any length when the matcher can go back.
      return [:ahead, look == 3 ? 1 : 0, inner] if @groups && look >= 2 && !(inner[0] == :cat && inner[1].size == 1 && inner[1][0][0] == :set)
      # Before or after the place: one character only, so that nothing has to be searched for.
      one = inner[0] == :cat && inner[1].size == 1 ? inner[1][0] : inner
      return [:look, look, one[1]] if one[0] == :set
      no("a look-around of more than one character") unless @groups && look < 2
      no("a group inside a look behind") if @count != before
      behind(look == 1, inner)
    end
    def escape
      c = take or no("a \\ at the end")
      return [:assert, ASSERTS[c]] if ASSERTS[c]
      s = shorthand(c)
      return [:set, s] if s
      case c
      when "x"
        m = @s[@i..].match(/\A\h{1,2}/) or no("\\x without digits")
        @i += m[0].size
        no("a byte that is not ASCII") if m[0].hex > 127
        [:set, fold(1 << m[0].hex)]
      when *ESCAPES.keys then [:set, 1 << ESCAPES[c]]
      when "g"
        # \g<name>: what the group of that name is made of, once more.
        m = @groups && @s[@i..].match(/\A<([\w-]+)>/) or no("\\g")
        @i += m[0].size
        [:call, m[1]]
      when "p", "P"
        # \p{L}: every character Ruby takes for it, as a table of ranges the matcher looks a character up in.
        m = @groups && @s[@i..].match(/\A\{\^?\w+\}/) or no("\\#{c}")
        @i += m[0].size
        own = begin; Regexp.new("\\#{c}#{m[0]}", @fold ? Regexp::IGNORECASE : 0, timeout: 120); rescue RegexpError; no("\\#{c}#{m[0]}"); end
        [:table, own]
      when "u"
        cp = unicode_escape
        cp > 127 ? (@groups ? wide([[cp].pack("U")]) : no("characters that are not ASCII")) : [:set, fold(1 << cp)]
      when /[1-9]/, "k"
        # \1, \k<name>: the text a group took, once more.
        no("\\#{c}") unless @groups
        if c == "k"
          m = @s[@i..].match(/\A<([\w-]+)>/) or no("\\k")
          @i += m[0].size
          at = @names[m[1]] or no("\\k<#{m[1]}> before its group")
        else
          m = @s[@i..].match(/\A\d*/)
          @i += m[0].size
          at = (c + m[0]).to_i
          no("\\#{at} with named groups, or before its group") if @named || at > @count
        end
        [:back, at]
      when /[GRXKNcCM]/ then no("\\#{c}")
      when /[a-zA-Z]/ then no("\\#{c}")
      else [:set, fold(1 << c.ord)]
      end
    end
    def shorthand(c)
      case c
      when "d" then DIGIT
      when "D" then all & ~DIGIT
      when "w" then WORD
      when "W" then all & ~WORD
      when "s" then SPACE
      when "S" then all & ~SPACE
      when "h" then HEX
      when "H" then all & ~HEX
      end
    end
    def klass
      from = @i - 1
      neg = peek == "^" ? (take; true) : false
      set = 0
      far = []
      first = true
      loop do
        c = take or no("an unmatched [")
        break if c == "]" && !first
        first = false
        return whole_class(from) if (c == "[" && peek != ":") || (c == "&" && peek == "&")
        if c == "[" && peek == ":"
          m = @s[@i..].match(/\A:(\^?)(\w+):\]/) or no("this class")
          @i += m[0].size
          p = POSIX[m[2]] or no("[:#{m[2]}:]")
          # What [[:alpha:]] takes of other scripts is Ruby's to know: such a pattern reads ASCII text only.
          @plain_only = true
          set |= m[1] == "^" ? ALL & ~p : p
          next
        end
        lo = c == "\\" ? class_escape : c.ord
        next if lo == :prop
        if lo.is_a?(Array) then set |= lo[0]; next end
        if peek == "-" && @s[@i + 1] && @s[@i + 1] != "]"
          take
          d = take
          hi = d == "\\" ? class_escape : d.ord
          no("a range that ends in a class") if hi.is_a?(Array)
          no("an empty range") if hi < lo
          if hi > 127
            no("a range from ASCII to past it, or of more than 512 letters") if lo < 128 || hi - lo > 512 || !@groups
            (lo..hi).each { far << [_1].pack("U") }
          else (lo..hi).each { set |= 1 << _1 } end
        elsif lo > 127 then @groups ? far << [lo].pack("U") : no("characters that are not ASCII")
        else set |= 1 << lo end
      end
      set = fold(set)
      return [:set, neg ? all & ~set : set] if far.empty? && !@class_prop
      @class_prop = false
      # Letters past ASCII among them, or \p{...}. What such a class takes is asked of Ruby itself, over every
      # character there is, and kept as a table of ranges: without regard to case Ruby does not treat a class as it
      # treats a letter alone (/[\u00e0\u00e2]/i does not take \u00c0, /\u00e0/i does).
      no("a class with letters past ASCII") unless @groups
      far.each { no("#{_1}, which without regard to case is more than one letter") if @fold && _1.match?(SEVERAL) }
      [:table, Regexp.new(@s[from...@i], @fold ? Regexp::IGNORECASE : 0, timeout: 120)]
    end
    # A class made of classes, or what two of them share (`[\\p{P}&&[^(]]`): what it takes is asked of Ruby itself.
    def whole_class(from)
      no("a class made of classes") unless @groups
      @i, open = from, 0
      loop do
        c = take or no("an unmatched [")
        if c == "\\" then take
        elsif c == "[" then open += 1
        elsif c == "]" then break if (open -= 1).zero? end
      end
      @class_prop = false
      [:table, Regexp.new(@s[from...@i], @fold ? Regexp::IGNORECASE : 0, timeout: 120)]
    rescue RegexpError => e
      no(e.message)
    end
    def class_escape
      c = take or no("a \\ at the end")
      s = shorthand(c)
      return [s] if s
      return 8 if c == "b"
      return ESCAPES[c] if ESCAPES[c]
      if c == "x"
        m = @s[@i..].match(/\A\h{1,2}/) or no("\\x without digits")
        @i += m[0].size
        no("a byte that is not ASCII") if m[0].hex > 127
        return m[0].hex
      end
      return unicode_escape if c == "u"
      if c == "p" || c == "P"
        # A property among the members: the whole class is asked of Ruby.
        m = @groups && @s[@i..].match(/\A\{\^?\w+\}/) or no("\\#{c} in a class")
        @i += m[0].size
        @class_prop = true
        return :prop
      end
      no("\\#{c} in a class") if c.match?(/[a-zA-Z0-9]/)
      c.ord
    end
    # \u00e9 and \u{1F600}: the number of one character.
    def unicode_escape
      m = @s[@i..].match(/\A(?:(\h{4})|\{(\h{1,6})\})/) or no("\\u that is not one character")
      @i += m[0].size
      (m[1] || m[2]).hex
    end

    # ---------- the program: 0 found, 1 one of a set, 2 either way, 3 go to, 4 a place, 5 a look to one side ----------

    def mask(set) = 16.times.map { (set >> (8 * _1)) & 255 }
    def here = @out.size
    def jump(to = 0) = (@out.push(to & 255, to >> 8); here - 2)
    def patch(at, to) = (@out[at] = to & 255; @out[at + 1] = to >> 8)
    def emit(n)
      no("it is too long") if @out.size > (@groups ? LONG : LIMIT)
      case n[0]
      when :cat then n[1].each { emit(_1) }
      when :set then @out.push(n[1] >> 128 == 1 ? 12 : 1, *mask(n[1]))
      when :assert then @out.push(4, n[1])
      when :look then @out.push(5, n[1] + (n[2] >> 128 == 1 ? 4 : 0), *mask(n[2]))
      when :bytes then @out.push(13, n[1].size, *n[1])
      when :back then (no("a back reference beside a group with options of its own") if @own_options; @out.push(17, n[1], @fold ? 1 : 0))
      when :table
        @out << 16
        ((@tables ||= {})[n[1]] ||= [n[1], []])[1] << jump
      when :behind
        @out.push(15, n[1], n[2])
        after = jump
        emit(n[3])
        @out << 0
        patch(after, here)
      when :group
        @out.push(6, 2 * n[1])
        emit(n[2])
        @out.push(6, 2 * n[1] + 1)
      when :slot then (no("a back reference beside a group with options of its own") if @own_options; @out.push(7, n[1], @fold ? 1 : 0))
      when :atomic
        @out << 10
        emit(n[1])
        @out << 11
      when :call
        d = (@defs || {})[n[1]] or no("\\g<#{n[1]}>, a group that is not there")
        no("a group that calls itself") if (@calling ||= []).include?(n[1])
        @calling << n[1]
        emit(d)
        @calling.pop
      when :ahead
        @out.push(8, n[1])
        after = jump
        emit(n[2])
        @out << 0
        patch(after, here)
      when :alt
        ends = []
        n[1].each_with_index do |a, i|
          if i < n[1].size - 1
            @out << 2
            x = jump
            y = jump
            patch(x, here)
            emit(a)
            @out << 3
            ends << jump
            patch(y, here)
          else emit(a) end
        end
        ends.each { patch(_1, here) }
      when :rep
        _, a, min, max, lazy = n
        either = lazy && @groups ? 9 : 2
        min.times { emit(a) }
        if max.nil?
          @out << either
          x = jump
          y = jump
          start = here - 5
          patch(x, here)
          emit(a)
          @out << 3
          jump(start)
          patch(y, here)
        else
          outs = []
          (max - min).times do
            @out << either
            x = jump
            outs << jump
            patch(x, here)
            emit(a)
          end
          outs.each { patch(_1, here) }
        end
      end
    end
  end
end
