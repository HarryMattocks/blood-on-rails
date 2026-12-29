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
              "punct" => (33..126).reject { (WORD >> _1) & 1 == 1 }.sum { 1 << _1 } }
    ESCAPES = { "n" => 10, "t" => 9, "r" => 13, "f" => 12, "v" => 11, "a" => 7, "e" => 27, "0" => 0 }
    ASSERTS = { "A" => 1, "z" => 2, "Z" => 3, "b" => 6, "B" => 7 }
    LIMIT = 4000

    def self.compile(re) = new(re).program

    def initialize(re)
      @re, @s, @i = re, re.source, 0
      no("the x option") if re.options & Regexp::EXTENDED != 0
      no("characters that are not ASCII") unless @s.ascii_only?
      @fold = re.options & Regexp::IGNORECASE != 0
      @dot = re.options & Regexp::MULTILINE != 0 ? ALL : ALL & ~(1 << 10)
    end
    def no(what) = raise(Unsupported.new("the pattern #{@re.inspect}: #{what}"))

    # The program in hexadecimal, so that it can stand among the program's texts.
    def program
      tree = alt
      no("an unmatched )") if @i < @s.size
      @out = []
      emit(tree)
      @out << 0
      no("it is too long") if @out.size > LIMIT
      @out.pack("C*").unpack1("H*")
    end

    private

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
      list << piece while @i < @s.size && peek != "|" && peek != ")"
      [:cat, list]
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
        no("a repeat of something that takes no character") if a[0] == :assert || a[0] == :look
        no("a possessive repeat") if peek == "+"
        take if peek == "?" # lazy or greedy finds the same texts
        no("a repeat of more than 64") if (max || min) > 64
        a = [:rep, a, min, max]
      end
      a
    end
    def atom
      c = take
      case c
      when "(" then group
      when "[" then [:set, fold(klass)]
      when "." then [:set, @dot]
      when "^" then [:assert, 4]
      when "$" then [:assert, 5]
      when "\\" then escape
      else [:set, fold(1 << c.ord)]
      end
    end
    def group
      look = nil
      if peek == "?"
        take
        case
        when @s[@i, 1] == ":" then take
        when @s[@i, 2] == "<=" then @i += 2; look = 0
        when @s[@i, 2] == "<!" then @i += 2; look = 1
        when @s[@i, 1] == "=" then take; look = 2
        when @s[@i, 1] == "!" then take; look = 3
        when (m = @s[@i..].match(/\A(<\w+>|'\w+')/)) then @i += m[0].size
        when @s[@i, 1] == "#" then @i = (@s.index(")", @i) || no("an unmatched (")) + 1; return [:cat, []]
        else no("a group that starts with (?#{@s[@i, 2]}")
        end
      end
      inner = alt
      no("an unmatched (") unless take == ")"
      return inner unless look
      # Before or after the place: one character only, so that nothing has to be searched for.
      one = inner[0] == :cat && inner[1].size == 1 ? inner[1][0] : inner
      no("a look-around of more than one character") unless one[0] == :set
      [:look, look, one[1]]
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
      when /[1-9kgpPGRXKuNcCM]/ then no("\\#{c}")
      when /[a-zA-Z]/ then no("\\#{c}")
      else [:set, fold(1 << c.ord)]
      end
    end
    def shorthand(c)
      case c
      when "d" then DIGIT
      when "D" then ALL & ~DIGIT
      when "w" then WORD
      when "W" then ALL & ~WORD
      when "s" then SPACE
      when "S" then ALL & ~SPACE
      when "h" then HEX
      when "H" then ALL & ~HEX
      end
    end
    def klass
      neg = peek == "^" ? (take; true) : false
      set = 0
      first = true
      loop do
        c = take or no("an unmatched [")
        break if c == "]" && !first
        first = false
        no("a class inside a class") if c == "[" && peek != ":"
        no("&& in a class") if c == "&" && peek == "&"
        if c == "[" && peek == ":"
          m = @s[@i..].match(/\A:(\^?)(\w+):\]/) or no("this class")
          @i += m[0].size
          p = POSIX[m[2]] or no("[:#{m[2]}:]")
          set |= m[1] == "^" ? ALL & ~p : p
          next
        end
        lo = c == "\\" ? class_escape : c.ord
        if lo.is_a?(Array) then set |= lo[0]; next end
        if peek == "-" && @s[@i + 1] && @s[@i + 1] != "]"
          take
          d = take
          hi = d == "\\" ? class_escape : d.ord
          no("a range that ends in a class") if hi.is_a?(Array)
          no("an empty range") if hi < lo
          (lo..hi).each { set |= 1 << _1 }
        else set |= 1 << lo end
      end
      set = fold(set)
      neg ? ALL & ~set : set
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
      no("\\#{c} in a class") if c.match?(/[a-zA-Z0-9]/)
      c.ord
    end

    # ---------- the program: 0 found, 1 one of a set, 2 either way, 3 go to, 4 a place, 5 a look to one side ----------

    def mask(set) = 16.times.map { (set >> (8 * _1)) & 255 }
    def here = @out.size
    def jump(to = 0) = (@out.push(to & 255, to >> 8); here - 2)
    def patch(at, to) = (@out[at] = to & 255; @out[at + 1] = to >> 8)
    def emit(n)
      no("it is too long") if @out.size > LIMIT
      case n[0]
      when :cat then n[1].each { emit(_1) }
      when :set then @out.push(1, *mask(n[1]))
      when :assert then @out.push(4, n[1])
      when :look then @out.push(5, n[1], *mask(n[2]))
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
        _, a, min, max = n
        min.times { emit(a) }
        if max.nil?
          @out << 2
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
            @out << 2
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
