# What is wrong with a text, in the words of CRuby's own grammar. Prism, which the engine reads programs with, finds the same faults
# but words them its own way; Ripper is that grammar, so it is asked once a text has been refused.
class << RubyVM::FrozenCore
  # The message for a SyntaxError, or nil when Ripper is not built or has nothing to say.
  def __complaint(text, path, line)
    return if @complaining

    @complaining = true
    begin
      @complaint ||= __make_complaint
      @complaint&.__of(text, path, line)
    rescue LoadError
      @complaint = false
      nil
    ensure
      @complaining = false
    end
  end

  def __make_complaint
    require "ripper"
    Class.new(Ripper) do
      def self.__of(text, path, line)
        c = new(text, path, line)
        c.parse
        c.__text
      end

      def initialize(text, path, line)
        super
        @__path = path
        @__lines = text.b.split("\n", -1)
        @__first = line
        @__said = []
      end

      # Leaving a loop that is not there is only found out later, when nothing else is wrong.
      def __text
        said = @__said.uniq.reject { |text| text.match?(/\A[^\n]*:\d+: Invalid (?:break|next|redo|yield)/n) }
        said.map.with_index { |text, i| i + 1 == said.size || text.end_with?("\n") ? text : "#{text}\n" }.join unless @__odd || said.empty?
      end

      def on_parse_error(message)
        # For this one the place is after the `\u{`.
        if message == "invalid Unicode escape" && token == "\\u{" then @__said << __placed(message, column + 3, 0)
        else @__said << __placed(message, column, token.to_s.bytesize)
        end
      end

      def compile_error(message)
        return if message.start_with?("identifier false")

        message = message.delete("\n")

        @__said << case message
                 when /\Aunterminated/ then __placed(message, (@__lines[lineno - @__first] || "").chomp("\r").bytesize, 0)
                 when /\A`(.+)' is not allowed as/ then __placed(message, column, $1.bytesize)
                 when /without identifiers is|\Aunknown regexp option/ then __placed(message, column, token.to_s.bytesize)
                 else "#{@__path}:#{lineno}: #{message}"
                 end
      end

      %i[on_alias_error on_assign_error on_class_name_error on_param_error].each { |name| define_method(name) { |*| @__odd = true if @__said.empty?; nil } }

      def __placed(message, from, size)
        head = "#{@__path}:#{lineno}: #{message}"
        source = (@__lines[lineno - @__first] || "").dup
        source.chomp!("\r")
        finish = source.bytesize
        stop = [from + size, finish].min
        from = [from, finish].min
        stop = from if stop < from
        left = stop > 30 ? stop - 30 : 0
        right = finish - stop > 30 ? stop + 30 : finish
        return head if right - left <= 4

        if left > 0
          left -= 1
          left -= 1 while left > 0 && source.getbyte(left) & 192 == 128
        end
        if right < finish
          right -= 1
          right -= 1 while right > stop && source.getbyte(right) & 192 == 128
        end
        mark = [from, left].max
        before = left > 0 ? "..." : ""
        out = "#{head}\n#{before}".b << source.byteslice(left, right - left)[/\A[^\0]*/n] << (right < finish ? "..." : "") << "\n#{before}"
        out << source.byteslice(left, mark - left).gsub(/[^\t]/n, " ") << "^" << "~" * [stop - mark - 1, 0].max << "\n"
      end
    end
  end
end
