# Symbols, their names and how they are shown.
%w[a a? a! a= A A= @a @@a $a $1 $-w [] []= ! != == === =~ !~ + - +@ -@ * ** / % < <= <=> > >= << >> & | ^ ~ ` a?= a!= 1a a-b @1 @@ $ $-ww é É= あ].each { |s| p s.to_sym, [s.to_sym] , { s.to_sym => 1 } }
["", " ", "a b", "a\nb", "\0", "a\0", "\u{1f600}", "\u200b", "é".encode("ISO-8859-1"), "あ".encode("EUC-JP"), "あ".encode("UTF-16LE"), "\xff".b].each { |s| p s.to_sym, s.to_sym.encoding, s.to_sym.to_s == s, { s.to_sym => 1 } }
begin; "\xff".to_sym; rescue => e; p e.class, e.message; end
p :a.to_s.frozen?, :a.name.frozen?, :a.name.equal?(:a.name), :a.to_s.equal?(:a.to_s)
p :b <=> :a, :a <=> "a", :a == "a", :a === :a, :abc[1], :abc[0, 2], :abc[/b./], :abc[5], :abc.slice(0..1)
p :abc.size, :é.length, :"".empty?, :az.succ, :aZ.swapcase, :éa.upcase, :ÉA.downcase, :éa.capitalize, :I.downcase(:turkic)
p :a.casecmp(:A), :a.casecmp("a"), :é.casecmp?(:É), :a.casecmp?(1), :abc =~ /c/, :abc.match(/b/), :abc.match?(/z/), :abc.start_with?("a", "b"), :abc.end_with?("bc")
p %w[a b].map(&:upcase), :upcase.to_proc.call("x"), :upcase.to_proc.lambda?, :upcase.to_proc.arity, :upcase.to_proc.parameters, :upcase.to_proc.equal?(:upcase.to_proc)
begin; :upcase.to_proc.call; rescue => e; p e.class, e.message; end
begin; :nope.to_proc.call(1); rescue => e; p e.class, e.message; end
begin; :a.dup.instance_variable_set(:@a, 1); rescue => e; p e.class, e.message; end
begin; Symbol.new; rescue => e; p e.class, e.message; end
p :a.frozen?, :a.dup.equal?(:a), :a.clone.equal?(:a), :a.hash == :a.hash, :a.to_sym, :a.id2name, Symbol.instance_method(:===) == Symbol.instance_method(:==)
puts :"foo bar".to_proc.inspect[/\(.*/]

# Broken text in US-ASCII or UTF-16 is still a symbol.
["h\xE9".dup.force_encoding("US-ASCII"), "a".dup.force_encoding("UTF-16LE"), "\xFF".b, "\xFF"].each do |s|
  t = s.to_sym
  p t, t.encoding, t.to_s == s, t.equal?(s.dup.to_sym), t == "h\u00E9".to_sym
rescue EncodingError => e
  puts e.message
end
