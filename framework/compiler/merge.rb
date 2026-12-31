module Bor
  # The same method, helper or template is compiled once for each page that uses it, because what it means may hang on
  # the controller and the action. Mostly it does not: then the functions are the same but for their numbers, and one of
  # them does for all. An app's layout would otherwise be there as often as it has pages.
  module Merge
    TEMP = /\b((?:nil_|[a-z])?)t(\d+)(?=\b|_[a-z]\b)/
    # A local of the app whose kind changed on the way has a second place (v_date_17__).
    AGAIN = /\b(v_\w*?_)(\d+)__\b(?!\()/
    # A local of an inlined block or helper says in its name which one (v_f12_p3_photo); a leap out of a block has a
    # number (blocks.rb).
    FRAME = /\bv_((?:[a-z]?\d+_)+)(?=\w)(?!\w*\()/
    LEAPS = 1_000_001
    LEAP = /\bcx\.rt\.jump (=|==) ([1-9]\d*)\b/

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
      return text unless tail == "}"
      @part_of = part_head(head, rest)
      @parts = []
      whole = [head, *cut_up(rest), tail].join("\n")
      [*@parts, whole].join("\n")
    ensure
      @part_of = nil
    end

    # ---------- parts of a long function as functions of their own ----------
    #
    # What Blood needs to compile a function grows much faster than the function: one of three thousand lines took
    # gigabytes. A run of statements none of whose names are asked for later is a function too, given what it reads and
    # what it changes. Only where every such name has a kind that is written down; any other run stays a block.
    PART = 40
    def part_head(head, lines)
      m = head.match(/\A(?:pub )?fn (\w+)\((mut cx: Cx.*)\) (?:-> .+? )?(needs \{[^}]*\} fails \{[^}]*\}) \{\z/) or return
      kinds = {}
      m[2].scan(/(?:\A|, )(?:mut )?(\w+): ((?:[^,(<]|\([^)]*\)|<(?:[^<>]|<[^<>]*>)*>)+)/) { |n, t| kinds[n] = t.strip }
      lines.each do |l|
        next unless (d = l.lstrip.match(/\Alet (\w+)(?:: ([^=]+?))? = (.*)/m))
        t = d[2] || kind_said(d[3])
        kinds[d[1]] = kinds.key?(d[1]) && kinds[d[1]] != t ? :several : t || :unknown
      end
      kinds.delete("cx")
      # `let .Some(t2) = t1 else`, `if t1 is .Some(t2) {`: what is in it.
      3.times do
        lines.each do |l|
          l.scan(/let \.Some\((\w+)\) = (?:cx\.)?(\w+) else|(\w+) is \.Some\((\w+)\)/) do |a, b, c, d|
            inner, outer = a ? [a, b] : [d, c]
            outer = kinds[outer] || @field_kinds&.[](outer)
            t = outer.is_a?(String) && outer[/\AOption<(.*)>\z/, 1]
            next unless t && inner.match?(/\At\d+\z/)
            kinds[inner] = kinds.key?(inner) && kinds[inner] != t ? :several : t
          end
        end
      end
      [m[1], m[3], kinds]
    end
    # The kind of what a line without one makes, where the line says it.
    def kind_said(code)
      case code
      when /\Acx\.rt\.begin\(\)\z/ then "u64"
      when /\A(?:true|false)\z/ then "bool"
      when /\Art\.S \{ v: \d+ \}\z/ then "rt.S"
      when /\Art\.civil\([^()]*\)\z/ then "rt.Civil"
      when /\Acx\.rt\.i(?:add|sub|mul)\([^()]*\)\?\z/ then "i64"
      when /\Acx\.a_(\w+)\[(?:[^\[\]]|\[[^\[\]]*\])*\]\[[^\[\]]*\]\z/ then @arrays&.[]($1)
      end
    end
    ZEROS = { "rt.Civil" => "rt.civil(0)", "i64" => "0", "u64" => "0", "u32" => "0", "i32" => "0", "f64" => "0.0", "bool" => "false", "rt.S" => "rt.S { v: 0 }", "Any" => "Any.N", "rt.Zt" => "rt.Zt { t: 0, z: 0 }" }
    # What gives a name: let, for, a pattern (`.Some(t1) =>`, `is .Some(t1) {`; `Option.Some(t1)` makes a value), a block's word.
    OWN = /\blet (?:mut )?(\w+)|(?:\bis |\blet )\.[A-Z]\w*\((\w+)\)|(?<![\w])\.[A-Z]\w*\((\w+)\)(?=[^{}\n]*=>)|\bfor (\w+) in|\{ (?:mut )?(\w+) =>/
    def bare_of(lines) = lines.join("\n").gsub(PLAIN) { |s| s.include?("$") ? s : "" }
    # Statements in a row put into functions, some hundred lines each. What a later statement asks for is declared here
    # and given to the function to fill.
    def in_parts(list)
      return list unless @part_of && list.sum { _1.lines.size } > PART * 2
      own = list.map { bare_of(_1.lines).scan(OWN).flatten.compact.uniq }
      out, i = [], 0
      while i < list.size - 1
        # What the function keeps for its whole length stays where it is.
        if list[i].names.any? { _1.start_with?("v_") } then out << list[i]; i += 1; next end
        j, size = i, 0
        while j < list.size - 1 && size < PART * 2
          size += list[j].lines.size
          j += 1
        end
        got = size >= PART && cut_out_of(list[i...j].flat_map(&:lines), list[i...j].flat_map(&:names).uniq, list[j..], own[j..])
        if got
          out.concat(got)
          i = j
        else
          out << list[i]
          i += 1
        end
      end
      out.concat(list[i..])
    end
    # The statements that stand for these lines, the call of a new function last; nil when they have to stay.
    def cut_out_of(lines, born, later, later_own)
      name, needs, kinds = @part_of
      # A name may stand at the end of a range: the two points before it are not those of a field.
      text = bare_of(lines).gsub("..", " .. ")
      return if text.match?(/\breturn\b/) || !loops_inside?(lines)
      own = text.scan(OWN).flatten.compact.uniq
      # A later statement that makes the name anew does not ask for this one.
      wanted = born.select { |n| k = later.index { |s| s.uses.include?(n) } and !later_own[k].include?(n) }
      return if wanted.any? { |n| !kinds[n].is_a?(String) || !(ZEROS.key?(kinds[n]) || kinds[n].start_with?("Option<")) }
      used = text.scan(/(?<![.\w])([a-z_]\w*)(?!\w*(?:\(|: ))/).flatten.uniq
      given = used.select { |n| n != "_" && kinds.key?(n) && !own.include?(n) }
      return if own.any? { |n| kinds.key?(n) && n.start_with?("v_") }
      return if given.any? { |n| !kinds[n].is_a?(String) || kinds[n].include?("Vec<") } || given.size + wanted.size > 24
      # A text given on (pushed into a list, say) would have to be moved, and what the part is given it only sees.
      return if given.any? { |n| kinds[n].match?(/\bstr\b/) && text.match?(/[(,] ?#{n}\)/) }
      return if (used - own - given - PART_WORDS - %w[_ cx rt std crypt http front app]).any? { |w| word_is_name?(w, text) }
      changed = given.select { |n| text.match?(/\(.*\bmut #{n}\b/) || text.match?(/(?<![.\w])#{n}(?:\.\d+)? (?:[-+*\/|&]|<<|>>)?= /) }
      # A name wanted later is filled, not made.
      inside = lines.flat_map do |l|
        if (m = l.match(/\A(\s*)let (\w+)(?:: [^=]+?)? = (.*)\z/m)) && wanted.include?(m[2]) then ["#{m[1]}#{m[2]} = #{m[3]}"]
        elsif (m = l.match(/\A\s*let \.Some\((\w+)\) = (.*)\z/m)) && wanted.include?(m[1])
          return nil unless l.rstrip.end_with?("}")
          ["let .Some(#{m[1]}_) = #{m[2]}", "#{m[1]} = #{m[1]}_"]
        else [l] end
      end
      return if wanted.any? { |n| inside.none? { |l| l.match?(/\A\s*#{n} = /) } }
      f = "#{name}_part#{@parts.size + 1}"
      all = given + wanted
      @parts << ["fn #{f}(mut cx: Cx#{all.map { |n| ", #{"mut " if changed.include?(n) || wanted.include?(n)}#{n}: #{kinds[n]}" }.join}) #{needs} {", *inside, "let _ = 0i64", "}"].join("\n")
      made = wanted.map { |n| Statement.new(["let #{n}: #{kinds[n]} = #{ZEROS[kinds[n]] || ".None"}"], [n], []) }
      made << Statement.new(["#{f}(mut cx#{all.map { |n| ", #{"mut " if changed.include?(n) || wanted.include?(n)}#{n}" }.join})?"], [], all)
    end
    PART_WORDS = %w[let if else while for in match is true false fail try catch mut loop break continue as i64 u64 u32 i32 u8 u16 f64 bool str needs fails none]
    # A small word stands for a value where it is not a field, a kind or a function.
    def word_is_name?(w, bare) = bare.match?(/(?<![.\w:])#{w}(?!\w|\s*[:(]|\.[A-Z])/)
    # Every break and continue has its loop within these lines.
    def loops_inside?(lines)
      open = []
      lines.each do |l|
        b = l.gsub(PLAIN, "")
        return false if b.match?(/\b(?:break|continue)\b/) && open.none? && !b.match?(/\b(?:while|for)\b.*\b(?:break|continue)\b/)
        b.scan(/[{}]/) { |c| c == "{" ? open << (b.match?(/\b(?:while|for)\b/) ? :loop : :other) : open.pop }
        return false if b.match?(/\b(?:break|continue)\b/) && open.none?(:loop) && !b.match?(/\b(?:while|for)\b/)
      end
      true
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
        # `else` on a line of its own goes on with the `if` before it.
        now[0].lstrip.start_with?("else") && out.any? ? out.last.concat(now) : out << now
        now = []
        depth = 0
      end
      out << now if now.any?
      out.map do |ls|
        first = ls[0].lstrip
        names = first.match?(/\Alet\b/) ? first[/\Alet\s+(.*?)(?::|\s=)/, 1].to_s.scan(/(?<![A-Za-z.])[a-z_]\w*/) - ["_"] : []
        Statement.new(ls, names, ls.join("\n").gsub(PLAIN) { |s| s.include?("$") ? s : "" }.scan(/[a-z_]\w*/).uniq)
      end
    end
    def cut_up(lines)
      list = statements(lines)
      # Inside each statement first.
      list.each { |s| s.lines = inner_cut(s.lines) if s.lines.size > LONG }
      list = in_parts(list)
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

    # What the compiler writes most often, each as one call instead of a run of lines: a text put together from texts, a
    # list of texts joined, a list without its nils. Names that are asked for later than the run are not touched by it.
    PUT_TOGETHER = /let (t\d+) = cx\.rt\.begin\(\)\n((?:cx\.rt\.add\([^\n]*\)\n){1,16})let (t\d+): rt\.S = cx\.rt\.done\(\1\)$/
    JOINED = /let (t\d+) = cx\.rt\.begin\(\)\nlet (t\d+) = true\nlet (t\d+): u64 = 0\nwhile \3 < cx\.a_rt_s\[(t\d+)\.to_u64\(\)\]\.len\(\) \{\nlet (t\d+) = cx\.a_rt_s\[\4\.to_u64\(\)\]\[\3\]\n\3 \+= 1\nif \2 \{ \2 = false \} else \{ cx\.rt\.add\(([^\n]*)\) \}\ncx\.rt\.add\(\5\)\n\}\nlet (t\d+): rt\.S = cx\.rt\.done\(\1\)$/
    WITHOUT_NIL = /let (t\d+): u32 = cx\.a_rt_s_new\(\[\]\)\nlet (t\d+): u64 = 0\nwhile \2 < cx\.a_option_rt_s\[(t\d+)\.to_u64\(\)\]\.len\(\) \{\nlet (t\d+) = cx\.a_option_rt_s\[\3\.to_u64\(\)\]\[\2\]\n\2 \+= 1\nif \4 is \.Some\((t\d+)\) \{\ncx\.a_rt_s\[\1\.to_u64\(\)\]\.push\(\5\)\n\}\n\}$/
    def shorter(text)
      text = text.gsub(PUT_TOGETHER) { "let #{$3}: rt.S = cx.rt.of([#{$2.lines(chomp: true).map { _1[/\Acx\.rt\.add\((.*)\)\z/, 1] }.join(", ")}])" }
      text = text.gsub(JOINED) { "let #{$7}: rt.S = join_texts(mut cx, #{$4}, #{$6})" }
      text.gsub(WITHOUT_NIL) { "let #{$1}: u32 = texts_there(mut cx, #{$3})" }
    end
    # The text with what the block makes of its code: a string's own words stay, what is put into it is code.
    def in_code(text, &change)
      text.split(/(#{PLAIN})/).each_with_index.map do |s, i|
        next change.(s) if i.even?
        s.include?("$") ? s.gsub(/\\.|\$(?:\w+|\{[^}]*\})/) { |x| x.start_with?("$") ? change.(x) : x } : s
      end.join
    end
    # Once as the methods and templates are, then once more as they are cut: two layouts that differ in one line have
    # all their other parts in common.
    def merged(fns)
      out, @merged = only_once(fns.map { |lines| shorter(lines.join("\n")) })
      cut = out.flat_map { |t| shallow(t).split(/\n(?=(?:pub )?fn )/) }
      # (The parts keep the numbers their function gave its leaps.)
      out, again = only_once(cut, numbered: true)
      to = @merged.transform_values { |f| again.fetch(f, f) }
      [out.join("\n"), @merged = to]
    end
    # The functions with one for each that is there several times, and which name stands for which.
    def only_once(texts, numbered: false)
      names = texts.map { |t| t[/\A(?:pub )?fn (\w+)/, 1] }
      known = names.compact.each_with_index.to_h
      # Numbers from one in each function, for its names and for its leaps out of a block. A leap that is made and caught
      # in one function never goes past it, so another function may have the same number.
      leaps = texts.map { |t| t.scan(LEAP).group_by(&:last).transform_values { |l| l.map(&:first).uniq.size } }
      homes = leaps.flat_map(&:keys).tally
      mine = leaps.map { |l| numbered ? {} : l.select { |n, both| both == 2 && homes[n] == 1 }.each_key.with_index.to_h }
      texts = texts.map do |t|
        seen = {}
        frames = {}
        places = {}
        own = mine.shift
        t = t.gsub(LEAP) { "cx.rt.jump #{$1} #{own[$2]&.then { |x| LEAPS + x } || $2}" } unless own.empty?
        in_code(t) { |c| c.gsub(TEMP) { "#{$1}t#{seen[$2] ||= seen.size + 1}" }.gsub(FRAME) { "v_#{frames[$1] ||= frames.size + 1}_" }.gsub(AGAIN) { "#{$1}#{places[$2] ||= places.size + 1}__" } }
      end
      parts = texts.map { |t| t.split(/\b([a-zA-Z_]\w*)(?=\()/) }
      # Two functions are the same when they read the same and what they call is the same. First all callees count as
      # the same, then only those of one class, until no class falls apart any more.
      klass = names.map { 0 }
      count = 1
      loop do
        table = {}
        now = parts.map.with_index do |ps, i|
          next i + 1_000_000 if names[i].nil?
          key = ps.each_with_index.map do |p, k|
            k.odd? && (j = known[p]) ? (j == i ? "\1" : "\2#{klass[j]}") : p
          end.join.hash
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
      out = parts.each_with_index.filter_map do |ps, i|
        next unless names[i].nil? || first[klass[i]] == i
        ps.each_with_index.map { |p, k| k.odd? ? to.fetch(p, p) : p }.join
      end
      [out, to]
    end
  end
  class Compiler
    prepend Merge
  end
end
