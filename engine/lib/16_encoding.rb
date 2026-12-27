class Encoding
  class CompatibilityError < EncodingError; end

  class UndefinedConversionError < EncodingError
    attr_reader :source_encoding_name, :destination_encoding_name, :source_encoding, :destination_encoding, :error_char
  end

  class InvalidByteSequenceError < EncodingError
    attr_reader :source_encoding_name, :destination_encoding_name, :source_encoding, :destination_encoding, :error_bytes, :readagain_bytes

    def incomplete_input? = @incomplete_input
  end

  class ConverterNotFoundError < EncodingError; end

  class << self
    undef_method :new
    undef_method :allocate

    def aliases = __aliases.to_h { |name, encoding| [name, encoding.name] }
    def name_list = list.map(&:name) + __aliases.map(&:first) + (default_internal ? [] : ["internal"])
  end

  def names
    out = [name]
    Encoding.__aliases.each { |other, encoding| out << other if encoding.equal?(self) }
    out
  end

  class Converter
    INVALID_MASK = 0xF
    INVALID_REPLACE = 0x2
    UNDEF_MASK = 0xF0
    UNDEF_REPLACE = 0x20
    UNDEF_HEX_CHARREF = 0x30
    PARTIAL_INPUT = 0x20000
    AFTER_OUTPUT = 0x40000
    UNIVERSAL_NEWLINE_DECORATOR = 0x100
    CRLF_NEWLINE_DECORATOR = 0x1000
    CR_NEWLINE_DECORATOR = 0x2000
    LF_NEWLINE_DECORATOR = 0x4000
    XML_TEXT_DECORATOR = 0x8000
    XML_ATTR_CONTENT_DECORATOR = 0x10000
    XML_ATTR_QUOTE_DECORATOR = 0x100000

    @@__newlines = 0x7F00
    @@__results = %i[invalid_byte_sequence undefined_conversion destination_buffer_full source_buffer_empty finished after_output incomplete_input]
    # What each flag is called, in a description and as a step.
    @@__decorators = [
      [0x100, "universal_newline"], [0x1000, "crlf_newline"], [0x2000, "cr_newline"], [0x4000, "lf_newline"],
      [0x8000, "xml_text"], [0x10000, "xml_attr_content"], [0x100000, "xml_attr_quote"]
    ]
    @@__steps = [
      [0x8000, "xml_text_escape"], [0x10000, "xml_attr_content_escape"], [0x100000, "xml_attr_quote"],
      [0x1000, "crlf_newline"], [0x2000, "cr_newline"], [0x4000, "lf_newline"], [0x100, "universal_newline"]
    ]

    class << self
      def asciicompat_encoding(encoding)
        found = __ascii(__name_of(Encoding.__given(encoding)))
        found && Encoding.find(found)
      end

      def search_convpath(source, destination, flags = nil, **options)
        flags, = __flags(flags, options)
        source = __name_of(Encoding.__given(source))
        destination = __name_of(Encoding.__given(destination))
        path = __path(source, destination)
        steps = __decorations(flags)
        raise __not_found(source, destination, flags) if path.nil? || steps.nil?

        names = path.split("\0", -1)
        found = []
        i = 0
        while i + 1 < names.size
          found << __pair(names[i], names[i + 1])
          i += 2
        end
        pair = found.last
        if Array === pair && !steps.empty? && __encodes(pair[0].name, pair[1].name) != 0
          found.pop if __encodes(pair[0].name, pair[1].name) == 1
          return found + steps + [pair]
        end
        found + steps
      end

      def __pair(source, destination) = source.empty? ? destination : [Encoding.find(source), Encoding.find(destination)]
      def __name_of(encoding) = Encoding === encoding ? encoding.name : encoding

      # The steps the flags ask for, or nil when they do not go together.
      def __decorations(flags)
        return unless [0, 0x100, 0x1000, 0x2000, 0x4000].include?(flags & @@__newlines)
        return if flags & XML_TEXT_DECORATOR != 0 && flags & XML_ATTR_CONTENT_DECORATOR != 0

        @@__steps.filter_map { |bit, name| name.dup if flags & bit != 0 }
      end

      def __describe(source, destination, flags)
        out = +""
        unless source.empty? && destination.empty?
          out << (source.empty? ? destination : destination.empty? ? source : "#{source} to #{destination}")
        end
        used = @@__decorators.filter_map { |bit, name| name if flags & bit != 0 }
        unless used.empty?
          out << " with " unless out.empty?
          out << used.join(",")
        end
        out.empty? ? "no-conversion" : out
      end

      def __not_found(source, destination, flags)
        ConverterNotFoundError.__new("code converter not found (#{__describe(source, destination, flags)})")
      end

      # Flags, replacement and fallback, from the options of `encode` or `new`.
      def __flags(flags, options)
        unless flags.nil?
          raise ArgumentError, "wrong number of arguments (given 4, expected 2..3)" unless options.empty?

          return [Integer.__int(flags), nil, nil]
        end
        return [0, nil, nil] if options.empty?

        bits = 0
        unless options[:invalid].nil?
          raise ArgumentError, "unknown value for invalid character option" unless options[:invalid] == :replace

          bits |= INVALID_REPLACE
        end
        unless options[:undef].nil?
          raise ArgumentError, "unknown value for undefined character option" unless options[:undef] == :replace

          bits |= UNDEF_REPLACE
        end
        replacement = options[:replace]
        bits |= UNDEF_REPLACE if !replacement.nil? && bits & INVALID_REPLACE == 0
        case (xml = options[:xml])
        when nil then nil
        when :text then bits |= XML_TEXT_DECORATOR | UNDEF_HEX_CHARREF
        when :attr then bits |= XML_ATTR_CONTENT_DECORATOR | XML_ATTR_QUOTE_DECORATOR | UNDEF_HEX_CHARREF
        when Symbol then raise ArgumentError, "unexpected value for xml option: #{xml}"
        else raise ArgumentError, "unexpected value for xml option"
        end
        bits = __newline_flags(bits, options)
        unless replacement.nil?
          replacement = String.__str(replacement)
          unless replacement.valid_encoding?
            raise ArgumentError, "replacement string is broken: #{replacement.dump} as #{replacement.encoding}"
          end
        end
        fallback = options[:fallback]
        fallback = Hash.try_convert(fallback) || (fallback if fallback.respond_to?(:[])) unless fallback.nil?
        [bits, replacement, fallback]
      end

      def __newline_flags(bits, options)
        case (newline = options[:newline])
        when nil then nil
        when :universal then bits |= UNIVERSAL_NEWLINE_DECORATOR
        when :crlf then bits |= CRLF_NEWLINE_DECORATOR
        when :cr then bits |= CR_NEWLINE_DECORATOR
        when :lf then bits |= LF_NEWLINE_DECORATOR
        when Symbol then raise ArgumentError, "unexpected value for newline option: #{newline}"
        else raise ArgumentError, "unexpected value for newline option"
        end
        given = false
        set = 0
        [
          [:universal_newline, UNIVERSAL_NEWLINE_DECORATOR], [:crlf_newline, CRLF_NEWLINE_DECORATOR],
          [:cr_newline, CR_NEWLINE_DECORATOR], [:lf_newline, LF_NEWLINE_DECORATOR]
        ].each do |name, bit|
          next if options[name].nil?

          given = true
          set |= bit if options[name]
        end
        return bits unless given
        return bits | set if newline.nil?

        __rb_warn(":newline option precedes other newline options") if $VERBOSE
        bits
      end
    end

    attr_reader :source_encoding, :destination_encoding

    def initialize(source, destination = (alone = true), flags = nil, **options)
      raise TypeError, "already initialized" if __open?

      path = alone ? Array.try_convert(source) : nil
      return __follow(path) if path
      raise ArgumentError, "wrong number of arguments (given 1, expected 2..3)" if alone

      flags, replacement = self.class.__flags(flags, options)
      __between(Encoding.__given(source), Encoding.__given(destination), flags, replacement)
    end

    def __between(source, destination, flags, replacement)
      from = Converter.__name_of(source)
      to = Converter.__name_of(destination)
      if !__open(from, to, flags) || (replacement && !__replace_with(replacement, replacement.encoding.name))
        raise Converter.__not_found(from, to, flags)
      end

      @source_encoding = source if Encoding === source
      @destination_encoding = destination if Encoding === destination
      self
    end

    def __follow(path)
      __blank
      path.each do |step|
        pair = Array.try_convert(step)
        if pair
          raise ArgumentError, "not a 2-element array in convpath" if pair.size != 2

          from = Encoding.__given(pair[0])
          to = Encoding.__given(pair[1])
          unless __add(Converter.__name_of(from), Converter.__name_of(to))
            raise ArgumentError, "adding conversion failed: #{Converter.__name_of(from)} to #{Converter.__name_of(to)}"
          end

          @source_encoding ||= from
          @destination_encoding = to
        else
          name = String.__str(step)
          raise ArgumentError, "decoration failed: #{name}" unless __add("", name)
        end
      end
      __name
    end

    def inspect
      return "#<#{self.class}: uninitialized>" unless __open?

      "#<#{self.class}: #{Converter.__describe(__text(0), __text(1), __num(1))}>"
    end

    def convpath = Array.__new(__num(0)) { |i| Converter.__pair(*__step(i).split("\0", -1)) }
    def ==(other) = Converter === other ? __same?(other) : nil

    def primitive_convert(input, output, offset = nil, size = nil, flags = nil, **options)
      __num(0)
      from = offset.nil? ? 0 : Integer.__int(offset)
      room = size.nil? ? 0 : Integer.__int(size)
      if !flags.nil?
        raise ArgumentError, "wrong number of arguments (given 6, expected 2..5)" unless options.empty?

        flags = Integer.__int(flags)
      else
        flags = (options[:partial_input] ? PARTIAL_INPUT : 0) | (options[:after_output] ? AFTER_OUTPUT : 0)
      end
      output = String.__str(output)
      input = String.__str(input) unless input.nil?
      raise ArgumentError, "cannot convert into the source string" if output.equal?(input)

      output.replace(output)
      from = output.bytesize if offset.nil?
      raise ArgumentError, "negative output_byteoffset" if from < 0
      raise ArgumentError, "output_byteoffset too big" if output.bytesize < from
      raise ArgumentError, "negative output_bytesize" if room < 0
      raise ArgumentError, "output_byteoffset+output_bytesize too big" if from + room > 0x7FFFFFFFFFFFFFFF

      result = __convert(input, output, from, size.nil? ? -1 : room, flags)
      output.force_encoding(@destination_encoding) if @destination_encoding
      @@__results[result]
    end

    def convert(source)
      __num(0)
      out = "".b
      case primitive_convert(String.__new(String.__str(source)), out, nil, nil, PARTIAL_INPUT)
      when :source_buffer_empty then out
      when :finished then raise ArgumentError, "converter already finished"
      else raise last_error
      end
    end

    def finish
      out = "".b
      raise last_error if primitive_convert(nil, out) != :finished

      out
    end

    def primitive_errinfo = [@@__results[__num(2)], __text(2), __text(3), __text(4), __text(5)]

    def insert_output(text)
      __num(0)
      name = __text(8)
      text = String.__str(text)
      text = text.encode(name) unless name.empty?
      raise ArgumentError, "too big string" unless __insert(text, name)
    end

    def putback(most = nil)
      count = __num(3)
      count = [Integer.__int(most), count].min unless most.nil?
      out = __putback(count < 0 ? 0 : count)
      @source_encoding ? out.force_encoding(@source_encoding) : out
    end

    def replacement
      __num(0)
      text = __text(6)
      raise UndefinedConversionError, "replacement character setup failed" if text.nil?

      text.force_encoding(__text(7))
    end

    def replacement=(text)
      __num(0)
      text = String.__str(text)
      raise UndefinedConversionError, "replacement character setup failed" unless __replace_with(text, text.encoding.name)
    end

    def last_error
      result = @@__results[__num(2)]
      case result
      when :invalid_byte_sequence, :incomplete_input
        bytes = __text(4)
        rest = __text(5)
        incomplete = result == :incomplete_input
        message =
          if incomplete then "incomplete #{bytes.dump} on #{__text(2)}"
          elsif !rest.empty? then "#{bytes.dump} followed by #{rest.dump} on #{__text(2)}"
          else "#{bytes.dump} on #{__text(2)}"
          end
        error = InvalidByteSequenceError.__new(message)
        error.instance_variable_set(:@error_bytes, bytes)
        error.instance_variable_set(:@readagain_bytes, incomplete || rest.empty? ? nil : rest)
        error.instance_variable_set(:@incomplete_input, incomplete)
      when :undefined_conversion
        bytes = __text(4)
        source = __text(2)
        destination = __text(3)
        found = Encoding.__given(source)
        char = Encoding === found ? bytes.dup.force_encoding(found) : bytes
        shown = source == "UTF-8" && char.valid_encoding? && char.size == 1 ? format("U+%04X", char.ord) : bytes.dump
        message =
          if source == __text(0) && destination == __text(1)
            "#{shown} from #{source} to #{destination}"
          else
            steps = Array.__new(__num(0)) { |i| __step(i).split("\0", -1) }
            "#{shown} to #{destination} in conversion from #{__text(0)}#{steps.map { |from, to| " to #{to}" unless from.empty? }.join}"
          end
        error = UndefinedConversionError.__new(message)
        error.instance_variable_set(:@error_char, char)
      else
        return
      end
      { source_encoding: __text(2), destination_encoding: __text(3) }.each do |name, value|
        error.instance_variable_set(:"@#{name}_name", value)
        found = Encoding.__given(value)
        error.instance_variable_set(:"@#{name}", found) if Encoding === found
      end
      error
    end

    # All of a text for String#encode, asking `fallback` for characters there is no way to write.
    def __whole(text, fallback)
      out = "".b
      input = String.__new(text)
      loop do
        case @@__results[__convert(input, out, out.bytesize, -1, 0)]
        when :finished then return out
        when :undefined_conversion
          raise last_error if fallback.nil?

          char = __text(4).force_encoding(__text(2))
          instead = Proc === fallback || Method === fallback ? fallback.call(char) : fallback[char]
          raise last_error if instead.nil?

          instead = String.__str(instead)
          raise ArgumentError, "too big fallback string" unless __insert(instead, instead.encoding.name)
        else
          raise last_error
        end
      end
    end
  end
end

class String
  def __encode(to = (bare = true), from = nil, **options)
    text, encoding = __transcode(bare, to, from, options)
    return dup if encoding.nil?

    text.equal?(self) ? dup.force_encoding(encoding) : __same_kind(text.force_encoding(encoding))
  end

  def encode!(to = (bare = true), from = nil, **options)
    raise FrozenError.__new("can't modify frozen #{self.class}: #{inspect}", receiver: self) if frozen?

    text, encoding = __transcode(bare, to, from, options)
    return self if encoding.nil?

    replace(text) unless text.equal?(self)
    force_encoding(encoding)
  end

  # The text in its new encoding, which is nil when nothing has to change.
  def __transcode(bare, to, from, options)
    flags, replacement, fallback = Encoding::Converter.__flags(nil, options)
    if bare
      to = Encoding.default_internal
      if to.nil?
        return [self, nil] if flags == 0

        to = encoding
      end
      explicit = flags & Encoding::Converter::INVALID_MASK != 0
      flags |= Encoding::Converter::INVALID_REPLACE | Encoding::Converter::UNDEF_REPLACE
    else
      explicit = true
      to = Encoding.__given(to)
    end
    source = from.nil? ? encoding : Encoding.__given(from)
    text = self
    source_name = Encoding::Converter.__name_of(source)
    name = Encoding::Converter.__name_of(to)
    known = Encoding === source && Encoding === to
    if flags & 0x11FF00 == 0
      if known && source.equal?(to)
        if flags & Encoding::Converter::INVALID_MASK != 0 && explicit
          copy = from.nil? ? self : dup.force_encoding(source)
          return [copy.__scrub(replacement, nil) || self, to]
        end
        return [self, from.nil? ? nil : to]
      end
      return [self, to] if known && source.ascii_compatible? && to.ascii_compatible? && ascii_only?
      return [self, from.nil? ? nil : to] if source_name.casecmp?(name)
    else
      if known && !source.ascii_compatible? && !to.ascii_compatible?
        # CRuby goes on with the text as it is when it cannot be turned into UTF-8.
        text = begin
          __encode(Encoding::UTF_8, source)
        rescue EncodingError
          self
        end
        source_name = "UTF-8"
      end
      source_name = name = "" if source_name.casecmp?(name)
    end
    converter = Encoding::Converter.__alloc.__between(source_name, name, flags, replacement)
    [converter.__whole(text, fallback), to]
  end

  def __same_kind(text) = instance_of?(String) ? text : self.class.__alloc.replace(text)
end
