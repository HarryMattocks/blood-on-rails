module Bor
  # The same method, helper or template is compiled once for each page that uses it, because what it means may hang on
  # the controller and the action. Mostly it does not: then the functions are the same but for their numbers, and one of
  # them does for all. An app's layout would otherwise be there as often as it has pages.
  module Merge
    TEMP = /\b((?:nil_|[neaplxr])?)t(\d+)\b/

    # What a controller keeps for a request (@title) has one place for all controllers, by its name and its kind: there
    # is only one controller in a request.
    def ivar_name(c, name)
      k = c && (Object.const_get(c.to_s) rescue nil)
      return super unless k.is_a?(Class) && k.respond_to?(:controller_path)
      t = @types[[:ivar, c, name]]
      return super if t.nil?
      slot = ((@slots ||= {})[t] ||= @slots.size)
      "iv_#{name.to_s.delete("@")}_#{slot}"
    end

    # Blood takes some five hundred statements after a `let` in one block, and a page can have more. Runs of statements
    # whose names nobody asks for later get a block of their own; what is asked for later stays outside.
    LONG = 60
    PLAIN = /"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])'/
    def shallow(text)
      return text if text.scan(/^\s*let /).size < 120
      head, *rest = text.lines(chomp: true)
      tail = rest.pop
      tail == "}" ? [head, *cut_up(rest), tail].join("\n") : text
    end
    Statement = Struct.new(:lines, :names, :uses)
    # The statements of a block: each a line, or all lines up to where its braces are closed.
    def statements(lines)
      out, now, depth = [], [], 0
      lines.each do |l|
        bare = l.gsub(PLAIN, "")
        now << l
        depth += bare.count("{") + bare.count("(") + bare.count("[") - bare.count("}") - bare.count(")") - bare.count("]")
        next if depth.positive?
        out << now
        now = []
        depth = 0
      end
      out << now if now.any?
      out.map do |ls|
        first = ls[0].lstrip
        names = first.match?(/\Alet\b/) ? first[/\Alet\s+(.*?)(?::|\s=)/, 1].to_s.scan(/[a-z_]\w*/) - ["_"] : []
        Statement.new(ls, names, ls.join("\n").gsub(PLAIN) { |s| s.include?("$") ? s : "" }.scan(/[a-z_]\w*/).uniq)
      end
    end
    def cut_up(lines)
      list = statements(lines)
      # Inside each statement first.
      list.each { |s| s.lines = inner_cut(s.lines) if s.lines.size > LONG }
      return list.flat_map(&:lines) if list.count { _1.names.any? } <= LONG
      born, last = {}, {}
      list.each_with_index do |s, i|
        s.uses.each { |u| last[u] = i if born.key?(u) }
        s.names.each { |n| born[n] = i; last[n] = i }
      end
      far = ->(s, i) { s.names.any? { |n| last[n] - i > LONG } }
      # The last statement may be the block's value, so it is never put away.
      out, run = [], []
      put_away = lambda do |part|
        ls = part.flat_map { |_, s| s.lines }
        out.concat(part.any? { |_, s| s.names.any? } && part.size > 3 ? ["{", *ls, "}"] : ls)
      end
      # All of the run up to the last place where nothing of it is asked for any more; the rest stays open.
      close = lambda do |all|
        upto, till = -1, -1
        run.each_with_index { |(i, s), k| till = [till, *s.names.map { last[_1] }].max; upto = k if till <= i }
        put_away.(run[0..upto]) if upto >= 0
        rest = run[(upto + 1)..]
        if all then out.concat(rest.flat_map { |_, s| s.lines }); rest = [] end
        run = rest
      end
      list.each_with_index do |s, i|
        if i == list.size - 1 || far.(s, i)
          close.(true)
          out.concat(s.lines)
          next
        end
        run << [i, s]
        close.(false) if run.size >= LONG
      end
      close.(true)
      out
    end
    # The blocks a statement holds: what stands between a line that opens one and the line that closes it.
    def inner_cut(lines)
      out, i = [], 0
      while i < lines.size
        l = lines[i]
        out << l
        i += 1
        next unless l.gsub(PLAIN, "").rstrip.end_with?("{")
        depth, from = 1, i
        while i < lines.size
          bare = lines[i].gsub(PLAIN, "")
          low = depth
          bare.each_char { |c| if c == "}" then depth -= 1; low = [low, depth].min elsif c == "{" then depth += 1 end }
          break if low.zero?
          i += 1
        end
        inside = lines[from...i]
        out.concat(inside.size > LONG ? cut_up(inside) : inside)
      end
      out
    end

    def merged(fns)
      texts = fns.map { |lines| lines.join("\n") }
      names = texts.map { |t| t[/\A(?:pub )?fn (\w+)/, 1] }
      known = names.compact.each_with_index.to_h
      # Numbers from one in each function.
      texts = texts.map do |t|
        seen = {}
        t.gsub(TEMP) { "#{$1}t#{seen[$2] ||= seen.size + 1}" }
      end
      calls = /\b(#{Regexp.union(["\0"])}|[A-Za-z_]\w*)(?=\()/
      parts = texts.map { |t| t.split(/\b([a-zA-Z_]\w*)(?=\()/) }
      # Two functions are the same when they read the same and what they call is the same. First all callees count as
      # the same, then only those of one class, until no class falls apart any more.
      klass = names.map { 0 }
      count = 1
      loop do
        table = {}
        now = parts.map.with_index do |ps, i|
          next i + 1_000_000 if names[i].nil?
          key = ps.each_with_index.map { |p, k| k.odd? && (j = known[p]) ? (j == i ? "\1" : "\2#{klass[j]}") : p }.join.hash
          table[key] ||= table.size
        end
        size = now.uniq.size
        klass = now
        break if size == count
        count = size
      end
      first = {}
      klass.each_with_index { |k, i| first[k] ||= i }
      to = names.each_with_index.filter_map { |n, i| [n, names[first[klass[i]]]] if n }.to_h
      parts.each_with_index.filter_map do |ps, i|
        next unless names[i].nil? || first[klass[i]] == i
        shallow(ps.each_with_index.map { |p, k| k.odd? ? to.fetch(p, p) : p }.join)
      end.then { |out| @merged = to; [out.join("\n"), to] }
    end
  end
  class Compiler
    prepend Merge
  end
end
