# Programs on a terminal of their own, after ext/pty/pty.c.
RubyVM::FrozenCore.built_in["pty"] = lambda do
  module PTY
    class ChildExited < RuntimeError
      def status = @status
      def __with(status)
        @status = status
        self
      end
    end

    class << self
      def open
        main, other, name = Process.__terminal(true)
        raise "can't get Master/Slave device" if main.nil?

        pair = [IO.for_fd(main, "r+", path: "masterpty:#{name}"), File.for_fd(other, "r+", path: name)]
        pair.each { |io| io.sync = true }
        return pair unless block_given?

        begin
          yield pair
        ensure
          pair.each { |io| io.close unless io.closed? }
        end
      end

      def spawn(*command, &block)
        command = [ENV["SHELL"] || Etc__.shell || "/bin/sh"] if command.empty?
        plan = Process.__plan(command)
        main, other, name = Process.__terminal(false)
        raise "can't get Master/Slave device" if main.nil?

        begin
          plan.on_terminal(other)
          pid, what = plan.run
          raise SystemCallError.__new(what || plan.name, -pid) if pid < 0
        rescue Exception
          Process.__close(main)
          raise
        ensure
          Process.__close(other)
        end
        reader = File.for_fd(main, "r", path: name)
        writer = File.for_fd(reader.fcntl(1030, 3), "w", path: name) if RUBY_PLATFORM.include?("linux")
        writer ||= File.for_fd(reader.fcntl(67, 3), "w", path: name)
        writer.sync = true
        return [reader, writer, pid] unless block

        begin
          block.call([reader, writer, pid])
        ensure
          Process.detach(pid) if Process.__waited(pid, Process::WNOHANG)[0] == 0
        end
        nil
      end
      alias getpty spawn

      def check(pid, raises = false)
        pid = Integer.__int32(pid)
        return nil if Process.__waited(pid, Process::WNOHANG | Process::WUNTRACED)[0] <= 0
        return $? unless raises

        state = if $?.stopped? then "stopped"
                else
                  begin
                    Process.kill(0, pid)
                    "changed"
                  rescue SystemCallError
                    "exited"
                  end
                end
        raise ChildExited.__new("pty - #{state}: #{pid}").__with($?)
      end
    end

    # The shell of the user, when the environment does not say.
    module Etc__
      def self.shell = Process.__entry(false, 1, ENV["USER"] || Process.__login)&.[](4)
    end

    def spawn(...) = PTY.spawn(...)
    def getpty(...) = PTY.getpty(...)
    private :spawn, :getpty
  end
end
