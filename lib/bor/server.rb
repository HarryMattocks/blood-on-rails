require "socket"
require_relative "builder"

module Bor
  # Runs the app: native servers in front, this Rails process behind them on a private port.
  class Server
    def initialize(app, binary, port:, workers:, public:, trace: false)
      @app, @binary, @port, @workers, @public, @trace = app, binary, port, workers, public, trace
    end

    def run
      rails = free_port
      env = { "BOR_PORT" => @port.to_s, "BOR_RAILS_PORT" => rails.to_s, "BOR_COOKIE_KEY" => @app.cookie_key,
              "BOR_DATABASE" => @app.database, "BOR_BIND" => (@public ? "all" : nil), "BOR_TRACE" => (@trace ? "1" : nil) }
      pids = Array.new(@workers) { start(env) }
      stopping = false
      # A native process that dies is started again, unless it cannot start at all.
      watcher = Thread.new do
        until stopping
          pid, status = Process.wait2(-1) rescue break
          next unless pids.delete(pid)
          break if stopping
          next if status.signaled? && [Signal.list["TERM"], Signal.list["INT"]].include?(status.termsig)
          if Process.clock_gettime(Process::CLOCK_MONOTONIC) - (@started || 0) < 2
            warn "bor: the native server stopped at start-up (#{status})"
            Process.kill(:TERM, Process.pid)
            break
          end
          warn "bor: a native server stopped (#{status}); starting another"
          pids << start(env)
        end
      end
      @started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      require "puma"
      require "puma/cli"
      ENV["PORT"] = rails.to_s
      puts "Blood on Rails: http://localhost:#{@port} (#{@workers} native, Rails behind)"
      args = ["-e", Rails.env.to_s, "-b", "tcp://127.0.0.1:#{rails}", "--silent"]
      ENV["BOR_CONFIG_RU"] = File.expand_path("config.ru")
      config = "config/puma.rb"
      args += ["-C", config] if File.exist?(config)
      Puma::CLI.new(args + [File.expand_path("behind.ru", __dir__)]).run
    ensure
      stopping = true
      pids&.each { |p| Process.kill(:TERM, p) rescue nil }
      watcher&.kill
    end

    private

    # In its own process group, so Ctrl-C reaches this process alone and it stops them in order.
    def start(env) = Process.spawn(env, @binary, pgroup: true)

    def free_port = TCPServer.open("127.0.0.1", 0) { |s| s.addr[1] }
  end
end
