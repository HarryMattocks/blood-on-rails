# Output, until IO is built: enough to run programs that print.
class Dir
  def self.pwd = __pwd
  def self.getwd = __pwd
end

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
