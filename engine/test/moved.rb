# A method's variables move when something it runs needs them kept: a match that sets $~, a binding, a block. Each of these
# operations runs other code between two uses of the variables.
def in_pattern(h, b) = case b; in /x/ then [h, b.to_s, $~[0]]; end
def in_when(h, b) = case b; when /x/ then [h, b, $&]; else [h] end
def in_splat(h, b) = case b; when *[1, /x/] then [h, b, $&]; end
class Matcher; def self.===(o) = o =~ /y/ ? true : false; end
def by_method(h, b) = case b; in Matcher then [h, b]; end
def rescued(h, b); begin; raise b; rescue *[ArgumentError, RuntimeError] => e; [h, b, e.message]; end; end
def global(h, b); $~ = /b/.match(b); [h, b, $~ && $`]; end
class Shows; def to_s = "s#{"q" =~ /q/}"; end
def joined(h, b) = ["#{b}-#{Shows.new}", h, b]
class Lists; def to_a = ("a" =~ /a/; [1, 2]); def to_ary = to_a; def to_hash = { k: 1 }; end
def spread(h, b); x, y = Lists.new; [x, y, h, b]; end
def splat(h, b) = [*Lists.new, h, b]
def keys(h, b); z = { **Lists.new, a: h }; [z, b]; end
class Keyed; def hash = ("a" =~ /a/; 1); def eql?(o) = true; end
def hashed(h, b); z = { Keyed.new => 1, Keyed.new => 2 }; [z.size, h, b]; end
def asked(h, b) = [defined?(String.new), h, b]
def symbol(h, b) = [:"#{b}y", h, b]
def range(h, b) = [(b..b), h, b]
class Object; def self.const_missing(n) = ("a" =~ /a/; n); end
def missing(h, b) = [NotThere, h, b]
def defining(h, b); self.class.class_eval { def zed = 1 }; def inner_one = 2; [h, b]; end
h = { "c" => 1 }
{ in_pattern: "axb", in_when: "axb", in_splat: "axb", by_method: "y", rescued: "no", global: "abc", joined: "j", spread: 1, splat: 2, keys: 3,
  hashed: 4, asked: 5, symbol: "s", range: 6, missing: 7, defining: 8 }.each do |name, b|
  3.times { p [name, send(name, h, b)] }
end
2.times { x, y = in_pattern(h, "x"); p x, y }
