module Kernel
  class << self
    %i[raise loop catch throw puts print p pp warn printf format sprintf Integer Float String Array Hash require
       require_relative load exit abort at_exit lambda proc rand srand sleep caller binding].each do |name|
      define_method(name, Kernel.instance_method(name)) if Kernel.private_method_defined?(name)
    end
  end
end

[NilClass, TrueClass, FalseClass, Integer, Float, Symbol].each do |c|
  c.singleton_class.undef_method(:new)
  c.singleton_class.undef_method(:allocate)
end

# Output, until IO is built: enough to run programs that print.
class IO
  def initialize(fd) = @fd = fd
  def write(*items) = items.sum { |item| text = item.to_s; __write(@fd, text); text.bytesize }

  def print(*items)
    items.each { |item| write(item) }
    nil
  end

  def <<(item)
    write(item)
    self
  end

  def puts(*items)
    write("\n") if items.empty?
    items.each { |item| __puts(item) }
    nil
  end

  def __puts(item)
    if Array === item
      item.each { |x| __puts(x) }
    else
      text = item.to_s
      write(text.end_with?("\n") ? text : "#{text}\n")
    end
  end

  def putc(item)
    write(Integer === item ? (item & 255).chr : item[0])
    item
  end

  def flush = self
  def sync = true
  def sync=(value)
    value
  end
  def fileno = @fd
  def tty? = false
  alias isatty tty?
end

STDOUT = IO.new(1)
STDERR = IO.new(2)
$stdout = STDOUT
$stderr = STDERR
$VERBOSE = false
$, = nil
$/ = "\n"
$LOAD_PATH = []
$LOADED_FEATURES = []
$__built_in = %w[enumerator thread fiber rational complex set]
$PROGRAM_NAME = nil
RUBY_VERSION = "3.3.14"
RUBY_ENGINE = "ruby"
RUBY_PLATFORM = "x86_64-linux"
RUBY_PATCHLEVEL = 252
ARGV = []

class Object
  private

  def __find_feature(path)
    names = path.end_with?(".rb") ? [path] : ["#{path}.rb"]
    names.each do |name|
      yield name if name.start_with?("/")
      $LOAD_PATH.each { |dir| yield "#{dir}/#{name}" }
    end
  end

  # Runs the program and reports as the ruby command does. Returns the exit status.
  def __start(path)
    status = 0
    begin
      __load(path, true).nil? and raise LoadError.new("cannot load such file -- #{path}", path: path)
    rescue SystemExit => e
      status = e.status
    rescue Exception => e
      $stderr.puts(e.full_message)
      status = 1
    end
    while (block = ($__at_exit || []).pop)
      begin
        block.call
      rescue SystemExit => e
        status = e.status
      rescue Exception => e
        $stderr.puts(e.full_message)
        status = 1
      end
    end
    status
  end
end

def self.to_s = "main"
def self.inspect = "main"
