class String
  include Comparable

  def each_byte
    return to_enum(:each_byte) { bytesize } unless block_given?

    i = 0
    while i < bytesize
      yield getbyte(i)
      i += 1
    end
    self
  end

  def each_char
    return to_enum(:each_char) { size } unless block_given?

    list = __chars
    i = 0
    while i < list.size
      yield list[i]
      i += 1
    end
    self
  end

  def each_codepoint
    return to_enum(:each_codepoint) { size } unless block_given?

    text = frozen? ? self : dup
    i = 0
    while i < text.bytesize
      yield text.__code(i)
      i += text.__step(i)
    end
    self
  end

  def each_grapheme_cluster(&block)
    return to_enum(:each_grapheme_cluster) { __graphemes.size } unless block

    __graphemes.each(&block)
    self
  end

  def each_line(separator = $/, chomp: false, &block)
    return separator.equal?($/) && !chomp ? to_enum(:each_line) : to_enum(:each_line, separator, chomp: chomp) unless block

    __lines(separator, chomp).each(&block)
    self
  end

  def bytes(&block) = block ? each_byte(&block) : __bytes
  def chars(&block) = block ? each_char(&block) : __chars
  def codepoints(&block) = block ? each_codepoint(&block) : __codepoints
  def grapheme_clusters(&block) = block ? each_grapheme_cluster(&block) : __graphemes
  def lines(separator = $/, chomp: false, &block) = block ? each_line(separator, chomp: chomp, &block) : __lines(separator, chomp)

  # What the regular expression engine takes as one character on screen.
  def __graphemes
    return __chars unless Encoding.__unicode?(encoding)

    if ascii_only?
      return include?("\r\n") ? __scan_plain("\r\n") : __chars
    end
    __clusters
  end

  def __scan_plain(pair)
    out = []
    __split(pair, -1).each_with_index do |part, i|
      out << pair.dup if i > 0
      out.concat(part.__chars)
    end
    out
  end

  def __split_each(*args, &block)
    __split(*args).each(&block)
    self
  end

  def upto(last, exclusive = false)
    return to_enum(:upto, last, exclusive) unless block_given?

    last = String.__str(last)
    encoding = Encoding.__common(self, last)
    plain = ascii_only? && last.ascii_only?
    if plain && bytesize == 1 && last.bytesize == 1
      from = getbyte(0)
      to = last.getbyte(0)
      to -= 1 if exclusive
      while from <= to
        yield from.chr.force_encoding(encoding)
        from += 1
      end
    elsif plain && __digits? && last.__digits?
      from = to_i
      to = last.to_i
      to -= 1 if exclusive
      width = bytesize
      while from <= to
        yield from.to_s.rjust(width, "0")
        from += 1
      end
    else
      order = self <=> last
      return self if order > 0 || (exclusive && order == 0)

      after = last.succ
      now = String.new(self)
      until now == after
        following = exclusive || now != last ? now.succ : nil
        yield now
        break if following.nil?

        now = String.__str(following)
        break if (exclusive && now == last) || now.bytesize > last.bytesize || now.empty?
      end
    end
    self
  end

  def scan(pattern)
    return __scan(pattern) unless block_given?

    pattern = __pattern(pattern)
    raise ArgumentError, "invalid byte sequence in #{encoding}" unless valid_encoding?

    size = bytesize
    from = 0
    last = nil
    while (match = __match_from(pattern, from))
      last = match
      from = match.__end_byte(0)
      from += from < size ? __step(from) : 1 if from == match.__begin_byte(0)
      yield match.size == 1 ? match[0] : match.captures
      raise "string modified" if bytesize != size
    end
    __set_match(last)
    self
  end

  # The halves of `sub` and `gsub` that run a block.
  def __sub_each!(pattern)
    pattern = __pattern(pattern)
    replace(self)
    match = __match_from(pattern, 0)
    return unless match

    size = bytesize
    text = "#{yield match[0]}"
    raise "string modified" if bytesize != size

    replace(self)
    __set_match(match)
    __put(match.__begin_byte(0), match.__end_byte(0), text)
  end

  def __sub_each(pattern, &block)
    __sub_each!(pattern, &block)
    self
  end

  def __gsub_each(pattern)
    return to_enum(:gsub, pattern) unless block_given?

    pattern = __pattern(pattern)
    size = bytesize
    from = at = 0
    last = out = nil
    while (match = __match_from(pattern, at))
      last = match
      first = match.__begin_byte(0)
      at = match.__end_byte(0)
      r = yield(match[0])
      text = String === r ? r : "#{r}"
      raise "string modified" if bytesize != size

      out ||= String.new.__set_enc(__enc)
      out.__append_slice(self, from, first - from)
      out << text
      from = at
      if first == at
        break if at >= size

        at += __step(at)
        out.__append_slice(self, from, at - from)
        from = at
      end
    end
    return String.new(self) unless last

    __set_match(last)
    out.__append_slice(self, from, size - from) if from < size
    out
  end

  def __gsub_each!(pattern, &block)
    return to_enum(:gsub!, pattern) unless block

    replace(self)
    text = __swap(__pattern(pattern), &block)
    text && replace(text)
  end

  def __swap(pattern)
    size = bytesize
    from = at = 0
    last = out = nil
    while (match = __match_from(pattern, at))
      last = match
      first = match.__begin_byte(0)
      at = match.__end_byte(0)
      r = yield(match[0])
      text = String === r ? r : "#{r}"
      raise "string modified" if bytesize != size

      out ||= String.new.__set_enc(__enc)
      out.__append_slice(self, from, first - from)
      out << text
      from = at
      if first == at
        break if at >= size

        at += __step(at)
        out.__append_slice(self, from, at - from)
        from = at
      end
    end
    return unless last

    __set_match(last)
    out.__append_slice(self, from, size - from) if from < size
    out
  end

  def scrub(replacement = nil, &block)
    __scrub(replacement, block) || String.new(self)
  end

  def scrub!(replacement = nil, &block)
    text = __scrub(replacement, block)
    text ? replace(text) : self
  end

  def __scrub(replacement, block)
    raise ArgumentError, "both of block and replacement given" if block && !replacement.nil?

    list = __broken
    return if list.nil?

    unless block
      return __mend(list, __scrubbed_with(replacement)) unless replacement.nil?

      # Unicode has a character for this. Others get a question mark.
      return __mend(list, Encoding.__unicode?(encoding) ? "\u{FFFD}".encode(encoding) : __question)
    end
    pieces = []
    i = 0
    while i < list.size
      pieces << __scrubbed_with(block.call(byteslice(list[i], list[i + 1] - list[i])))
      i += 2
    end
    __mend(list, pieces)
  end

  def __question = encoding.ascii_compatible? ? "?" : "?".encode(encoding)

  def __scrubbed_with(text)
    text = String.__str(text)
    raise ArgumentError, "replacement must be valid byte sequence '#{text.inspect}'" unless text.valid_encoding?

    if text.encoding != encoding && !(encoding.ascii_compatible? && text.ascii_only?)
      raise Encoding::CompatibilityError, "incompatible character encodings: #{encoding} and #{text.encoding}"
    end
    text
  end

  # The encodings Ruby normalizes through UTF-8.
  def __normal_by_way?
    case encoding
    when Encoding::UTF_16BE, Encoding::UTF_16LE, Encoding::UTF_32BE, Encoding::UTF_32LE, Encoding::GB18030, Encoding::UCS_2BE, Encoding::UCS_4BE
      true
    else
      raise Encoding::CompatibilityError, "Unicode Normalization not appropriate for #{encoding}"
    end
  end

  def __normal_form(form)
    case form
    when :nfc then 0
    when :nfd then 1
    when :nfkc then 2
    when :nfkd then 3
    else raise ArgumentError, "Invalid normalization form #{form}."
    end
  end

  def unicode_normalize(form = :nfc)
    return __normal(__normal_form(form)) if encoding == Encoding::UTF_8
    return self if encoding == Encoding::US_ASCII

    __normal_by_way?
    encode(Encoding::UTF_8).unicode_normalize(form).encode(encoding)
  end

  def unicode_normalize!(form = :nfc) = replace(unicode_normalize(form))

  def unicode_normalized?(form = :nfc)
    if encoding == Encoding::UTF_8
      form = __normal_form(form)
      __normal(form & 1) == self && (form < 2 || !__compatible?)
    else
      encoding == Encoding::US_ASCII || (__normal_by_way? && encode(Encoding::UTF_8).unicode_normalized?(form))
    end
  end

  def unpack(format, offset: 0, &block)
    list = __unpack(format, offset, false)
    return list unless block

    list.each(&block)
    nil
  end

  def unpack1(format, offset: 0) = __unpack(format, offset, true)
end

class Array
  def pack(format, buffer: nil) = __pack(format, buffer)
end
