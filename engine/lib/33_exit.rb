# How a program ends, after CRuby's eval.c and eval_jump.c.
module Kernel
  private

  def abort(message = (none = true; nil))
    if none
      $stderr.write($!.full_message) if $!
      raise SystemExit.__new(1, "exit")
    end
    message = String.__given(message)
    $stderr.puts(message)
    raise SystemExit.__new(1, message)
  end

  def exit(status = true) = raise(SystemExit.__new(__exit_status(status), "exit"))
  # At once: no at_exit, no ensure, nothing written that still waits.
  def exit!(status = false) = Signal.__quit(__exit_status(status) & 255)
  def __exit_status(status) = status == true ? 0 : status == false ? 1 : Integer.__int32(status)

  def at_exit(&block)
    raise ArgumentError, "called without a block" unless block

    ($__at_exit ||= []) << block
    block
  end

  # Runs the program and reports as the ruby command does. Returns the exit status.
  def __start(path)
    Signal.__begin
    error = nil
    begin
      __run_file(path, nil, self, nil, path).nil? and raise LoadError.__new("cannot load such file -- #{path}", path: path)
    rescue Exception => e
      error = e
    end
    status, signal = __finish(error)
    ObjectSpace.__finalize_all
    RubyVM::FrozenCore.__close
    signal ? -signal : status & 255
  end

  def __finish(error)
    late = __teardown(error)
    status, signal, = late.nil? || late.equal?(error) ? [0, nil] : __ending(late)
    if error
      its_status, its_signal, says = __ending(error)
      status = its_status || status unless late && !late.equal?(error) && __ending(late)[0]
      signal = its_signal || signal
    end
    Thread.current.__over
    list = Thread.list
    me = Thread.current
    others = []
    while (t = list.__pop)
      unless t.equal?(me)
        t.kill
        others.__push(t)
      end
    end
    while (t = others.__pop)
      t.join rescue nil
    end
    error.__print if says
    [status || 0, signal]
  end

  # What an error that nobody rescued makes of the exit: a status or a signal, and whether it is shown.
  def __ending(error)
    case error
    when SystemExit then [error.status, nil, false]
    when SignalException then [nil, error.signo, !error.instance_of?(SignalException)]
    else
      # Writing to a standard output that nobody reads any more ends the program by SIGPIPE, without a word.
      signal = SystemCallError === error ? error.instance_variable_get(:@__signo) : nil
      signal ? [nil, signal, false] : [1, nil, true]
    end
  end

  # Runs what waits for the end of the program, with `$!` as it was. Returns the last error.
  def __teardown(error)
    if error
      begin
        __raise(error)
      rescue Exception
        return __run_exits(error)
      end
    end
    __run_exits(nil)
  end

  def __run_exits(last)
    begin
      Thread.current.__schedule_with(nil)
    rescue Exception => e
      __report(last = e)
    end
    begin
      Signal.__at_exit
    rescue Exception => e
      last = e
    end
    __run_blocks(last)
  end

  # The error of one block is `$!` in the ones after it.
  def __run_blocks(last)
    ended = false
    while (block = $__at_exit&.__pop)
      begin
        block.call
      rescue Exception => e
        # A `return` out of the program is no error that the next ones see.
        if LocalJumpError === e && e.reason == :return && e.__outermost?
          $stderr.write("#{$0}: unexpected return\n")
          ended = true
          next
        end
        __report(e)
        return __run_blocks(e)
      end
    end
    last.nil? && ended ? SystemExit.__new(1, "exit") : last
  end

  def __report(error) = __ending(error)[2] && error.__print
end

class Binding
  def irb
    require "irb"
    irb
  end
end
