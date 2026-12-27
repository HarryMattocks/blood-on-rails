# require, load and autoload.
dir = "/tmp/bor-load-#{ENV["USER"]}"
Dir.mkdir(dir) unless Dir.exist?(dir)
Dir.mkdir("#{dir}/sub") unless Dir.exist?("#{dir}/sub")
write = ->(name, text) { File.write("#{dir}/#{name}", text) }
at_exit { Dir["#{dir}/**/*.rb"].each { |f| File.delete(f) } }
show = lambda do |*values|
  puts values.map { |v| v.inspect.gsub(dir, "DIR") }.join(" ")
rescue => e
  puts "#{e.class}: #{e.message}"
end
try = lambda do |&block|
  show.(block.call)
rescue ScriptError, StandardError => e
  puts "#{e.class}: #{e.message.gsub(dir, "DIR")}"
end

$LOAD_PATH.unshift(dir)
write.("one.rb", "$ran = ($ran || 0) + 1\nputs __FILE__.sub(#{dir.dump}, 'DIR')\n")
show.(require("one"), require("one"), require("one.rb"), require("#{dir}/one"), require("#{dir}/sub/../one.rb"), $ran)
show.($LOADED_FEATURES.last, $".equal?($LOADED_FEATURES), $:.equal?($LOAD_PATH))
show.($LOAD_PATH.resolve_feature_path("one"), $LOAD_PATH.resolve_feature_path("nowhere"))
$LOADED_FEATURES.pop
show.(require("one"), $ran)
try.() { require "nowhere" }
begin
  require "nowhere/at/all"
rescue LoadError => e
  show.(e.path)
end
try.() { require nil }
try.() { require_relative "nowhere" }
show.(load("one.rb"), load("#{dir}/one.rb"), $ran)
try.() { load "one" }
show.(require("set"), require("rational.so"), require("thread"), require("enumerator"))

# Files that need each other, and one that fails.
write.("a.rb", "puts 'a in'\nputs require('b')\nputs 'a out'\n")
write.("b.rb", "puts 'b in'\nputs require('a')\nputs 'b out'\n")
show.(require("a"))
write.("bad.rb", "puts 'bad'\nraise 'no' unless $good\n")
try.() { require "bad" }
$good = true
show.(require("bad"), require("bad"))
write.("syntax.rb", "def x\n")
begin
  require "syntax"
rescue SyntaxError => e
  show.(e.class, e.path)
end

# A wrapped load leaves nothing behind.
write.("wrapped.rb", "class Inside; def self.x = name; end\ndef helper = :helped\nINSIDE = 5\nputs Inside.x.sub(/0x\\h+/, 'X'), helper, self.inspect, Module.nesting.size\n")
load("wrapped.rb", true)
show.(defined?(Inside), defined?(INSIDE), respond_to?(:helper, true))
module Keep; end
load("wrapped.rb", Keep)
show.(Keep::INSIDE, Keep.constants.sort, Keep.private_instance_methods(false))

# Constants loaded on first use.
write.("auto_one.rb", "puts 'loading AutoOne'\nmodule Auto\n  class AutoOne; show = Auto.autoload?(:AutoOne); p show; end\nend\n")
module Auto
  autoload :AutoOne, "auto_one"
  autoload :Missing, "auto_missing"
  autoload :Never, "auto_never"
  autoload :String, "auto_string"
end
show.(Auto.autoload?(:AutoOne), Auto.const_defined?(:AutoOne), Auto.constants.sort, defined?(Auto::AutoOne))
show.(Auto::AutoOne, Auto.autoload?(:AutoOne))
write.("auto_missing.rb", "puts 'loading Missing'\n")
try.() { Auto::Missing }
show.(Auto.constants.include?(:Missing))
try.() { Auto::Never }
show.(Auto.autoload?(:Never))
# While its file runs, the constant is not there: the file sees the outer one.
write.("auto_string.rb", "module Auto\n  p String, const_defined?(:String, false)\n  String = Class.new(::String)\n  p String\nend\n")
module Auto; show = String.new("x").class; p show; end
write.("reopen.rb", "class Reopen; def self.a = 1; end\n")
autoload :Reopen, "reopen"
class Reopen; def self.b = 2; end
show.(Reopen.a, Reopen.b, autoload?(:Reopen))
autoload :Set2, "one"
show.(autoload?(:Set2), defined?(Set2), Object.const_defined?(:Set2))
try.() { Object.autoload "lower", "x" }
try.() { Object.autoload :Empty, "" }
autoload :Gone, "gone"
show.(Object.__send__(:remove_const, :Gone), autoload?(:Gone))
module Watch
  def self.const_added(name) = (puts "added #{name}"; super)
  autoload :Thing, "thing"
  autoload :Thing, "thing"
end
class Parent; autoload :Child, "child"; end
class Below < Parent; end
show.(Below.autoload?(:Child), Below.autoload?(:Child, false))

# Two threads want the same constant and the same file.
write.("slow.rb", "puts 'slow in'\nsleep 0.05\nclass Slow; X = 1; end\nputs 'slow out'\n")
autoload :Slow, "slow"
show.(4.times.map { Thread.new { Slow::X } }.map(&:value))
write.("slower.rb", "sleep 0.05\nputs 'slower'\n")
show.(4.times.map { Thread.new { require "slower" } }.map(&:value).sort_by(&:to_s))
$VERBOSE = true
$stderr = $stdout
autoload :Quiet, "quiet"
write.("quiet.rb", "")
try.() { Quiet }
