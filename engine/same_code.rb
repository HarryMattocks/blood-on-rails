# frozen_string_literal: true

# Compile Ruby files with the engine's compiler and with CRuby's own, and show where the code differs.
# Usage: ruby same_code.rb ENGINE FILE_OR_FOLDER...    (JOBS=3, SHOW=5 differing pieces)
require "tmpdir"
require_relative "pack"

module SameCode
  # An image's words read back.
  class Image
    attr_reader :scripts
    def initialize(bytes)
      @b, @at = bytes, 8
      @strings = Array.new(word) { len, enc = word, word; s = @b.byteslice(@at, len); @at += (len + 3) / 4 * 4; [s, enc] }
      @values = Array.new(word) do
        tag = word
        [tag, *words({ 0 => 0, 1 => 0, 2 => 0, 3 => 2, 5 => 2, 8 => 2, 12 => 2, 13 => 2, 11 => 3 }.fetch(tag) { tag == 9 ? peek + 1 : tag == 10 ? peek * 2 + 1 : 1 })]
      end
      @calls = Array.new(word) { [word, word, word, words(word)] }
      @iseqs = Array.new(word) { words(word) }
      @scripts = Array.new(word) { [@strings[word][0], word] }.to_h
    end

    NAMES = Pack::OPS.invert.freeze
    KINDS = Pack::OPS.keys.to_h { [Pack::OPS[_1], (Pack::OPERANDS.key?(_1) ? Pack::OPERANDS[_1] : "").delete("x")] }.freeze

    # Every piece of code in a script, in the order it is mentioned: [title, lines].
    def pieces(script)
      queue, out = [script], []
      seen = 0
      while (i = queue[seen])
        seen += 1
        out << piece(@iseqs[i], queue)
      end
      out
    end

    private
      def word = @b.unpack1("V", offset: @at).tap { @at += 4 }
      def words(n) = @b.unpack("V#{n}", offset: @at).tap { @at += 4 * n }
      def peek = @b.unpack1("V", offset: @at)
      def text(i) = @strings[i].then { |s, e| "#{s.inspect}#{"/#{e}" if e != 1 && !(e == 2 && s.ascii_only?)}" }
      def string(i) = @strings[i].then { |s, e| "#{s.b.inspect}/#{e}" }

      def value(i)
        tag, *w = @values[i]
        case tag
        when 0 then "nil"
        when 1 then "false"
        when 2 then "true"
        when 3 then w.pack("V2").unpack1("q<").to_s
        when 5 then "float #{w.pack("V2").unpack1("E").inspect}"
        when 7 then ":#{string(w[0])}"
        when 8 then "/#{string(w[0])}/#{w[1]}"
        when 9 then "[#{w.drop(1).map { value(_1) }.join(", ")}]"
        when 10 then "{#{w.drop(1).map { value(_1) }.join(", ")}}"
        when 11 then "#{value(w[0])}..#{value(w[1])} #{w[2]}"
        when 12, 13 then "(#{value(w[0])} #{value(w[1])} #{tag})"
        else "<#{tag} #{string(w[0])}>"
        end
      end

      def piece(w, queue)
        at = 0
        take = ->(n) { w[at, n].tap { at += n } }
        kind, name, path, first, locals, stack, lead, nopts = take[8]
        opts = take[nopts]
        rest, posts, post_at, nkeys, required, kwbits = take[6]
        keys = take[nkeys * 2].each_slice(2).map { |k, v| "#{value(k)}=#{v == 0 ? "-" : value(v - 1)}" }
        kwrest, block, flags, nnames = take[4]
        names = take[nnames].map { _1 == 0 ? "?" : text(_1 - 1) }
        code = take[take[1][0]]
        catches = take[take[1][0] * 6]
        lines = take[take[1][0] * 2].each_slice(2).to_h
        stops = take[take[1][0]].map { |x| "#{x & 0x1fffffff}#{" start" if x & Pack::STOP_START != 0}#{" line" if x & Pack::STOP_LINE != 0}#{" rescue" if x & Pack::STOP_RESCUE != 0}" }
        child = ->(i) { queue << i - 1; "##{queue.size - 1}" }
        out = ["#{kind} #{@strings[name][0].b.inspect} #{text(path)}", "first #{first}", "locals #{locals} #{names.join(" ")}", "stack #{stack}",
          "params lead=#{lead} opts=#{opts} rest=#{rest} posts=#{posts}@#{post_at} keys=#{keys}/#{required} bits=#{kwbits} kwrest=#{kwrest} block=#{block} flags=#{flags & 5}"]
        pc = 0
        while pc < code.size
          op = code[pc]
          kinds = KINDS[op]
          args = kinds.each_char.with_index(1).map do |k, n|
            x = code[pc + n]
            case k
            when "v" then value(x)
            when "y" then text(x)
            when "n" then x.to_s
            when "l" then ">#{x}"
            when "i" then x == 0 ? "-" : child[x]
            when "c" then @calls[x].then { |m, f, c, ks| "#{m == 0 ? "-" : text(m - 1)} f#{f} n#{c}#{" #{ks.map { |v| value(v) }}" if ks.any?}" }
            end
          end
          out << "#{pc} #{NAMES[op]} #{args.join(", ")}#{"   (line #{lines[pc]})" if lines[pc]}"
          pc += 1 + kinds.size
        end
        catches.each_slice(6) { |k, i, from, to, cont, sp| out << "catch #{Pack::CATCH.key(k)} #{i == 0 ? "-" : child[i]} #{from}..#{to} -> #{cont} sp=#{sp}" }
        out << "stops #{stops.join(", ")}"
      end
  end

  module_function

  def compare(engine, files)
    same = diff = 0
    shown, reasons = [], Hash.new(0)
    Dir.mktmpdir do |dir|
      theirs, files = files.filter_map do |f|
        [f, Image.new(Pack.new.tap { _1.compile(f) }.to_s)]
      rescue SyntaxError, StandardError => e
        reasons["CRuby: #{e.class} #{e.message[0, 60].inspect}"] += 1
        nil
      end.then { |l| [l.to_h, l.map(&:first)] }
      out = "#{dir}/out"
      errors = IO.popen([engine, "--compile", out, *files.map { File.expand_path(_1) }], err: %i[child out], &:read)
      return [0, files.size, [["#{files.size} files", ["engine died: #{$?}", *errors.lines.last(5)]]], reasons.merge("engine died" => 1)] unless File.exist?(out)
      ours = Image.new(File.binread(out))
      files.each do |f|
        full = File.expand_path(f)
        mine = ours.scripts[full.b] || ours.scripts[full]
        unless mine
          why = errors.lines.grep(/\A#{Regexp.escape(full)}[: ]/).first || "nothing said"
          diff += 1; reasons["not compiled: #{why.sub(full, "").sub(/\d+/, "").strip}"[0, 100]] += 1
          shown << [f, [why]]
          next
        end
        a = theirs[f].pieces(theirs[f].scripts.values[0])
        b = ours.pieces(mine)
        a.zip(b) do |x, y|
          if x == y then same += 1; next end
          diff += 1
          y ||= []
          i = (0...[x.size, y.size].max).find { x[_1] != y[_1] }
          strip = ->(s) { s.to_s.gsub(/"(\\.|[^"])*"|\d+/, "_")[0, 60] }
          why = "#{strip[x[i]]}  |  #{strip[y[i]]}"
          reasons[why] += 1
          next if reasons[why] > ENV.fetch("EACH", 1).to_i
          shown << ["#{f} #{x[0]} #{x[1]}", [*x[[i - 4, 0].max...i].map { "    #{_1}" }, "  - #{x[i]}", "  - #{x[i + 1]}", "  + #{y[i]}", "  + #{y[i + 1]}"]]
          break if ENV["ALL"].nil?
        end
      end
    end
    [same, diff, shown.first(ENV.fetch("SHOW", 5).to_i), reasons]
  end

  def main(engine, *paths)
    files = paths.flat_map { File.directory?(_1) ? Dir["#{_1}/**/*.rb"].sort : [_1] }
    slices = files.each_slice(60).to_a
    queue = slices.each_with_index.to_a
    results = Array.new(slices.size)
    workers = Array.new([ENV.fetch("JOBS", 3).to_i, slices.size].min) do |n|
      IO.popen("-") || begin
        $stderr.reopen(File::NULL) unless ENV["DEBUG"]
        $stdout.binmode
        queue.each { |s, i| Marshal.dump([i, compare(engine, s)], $stdout) if i % [ENV.fetch("JOBS", 3).to_i, slices.size].min == n }
        exit!($stdout.flush ? 0 : 1)
      end
    end
    workers.each { |io| io.binmode; until io.eof?; i, r = Marshal.load(io); results[i] = r; end; io.close }
    results.compact!
    results.flat_map { _1[2] }.first(ENV.fetch("SHOW", 5).to_i).each { |title, lines| puts title, lines }
    reasons = results.map { _1[3] }.reduce { |a, b| a.merge(b) { |_, x, y| x + y } } || {}
    reasons.sort_by { -_2 }.first(ENV.fetch("TOP", 25).to_i).each { |r, n| puts "%6d %s" % [n, r] }
    puts "#{files.size} files: #{results.sum { _1[0] }} pieces the same, #{results.sum { _1[1] }} different"
  end
end

SameCode.main(*ARGV) if $PROGRAM_NAME == __FILE__
