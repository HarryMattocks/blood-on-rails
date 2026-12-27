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
      env = { "BOR_PORT" => @port.to_s, "BOR_RAILS_PORT" => rails.to_s, "BOR_COOKIE_KEY" => @app.cookie_key, "BOR_SIGNED_KEY" => @app.signed_key,
              "BOR_DATABASE" => @app.database, "BOR_BIND" => (@public ? "all" : nil), "BOR_TRACE" => (@trace ? "1" : nil) }
      @running = {}
      @workers.times { start(env) }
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
      @stopping = true
      @running&.each_key { |pid| Process.kill(:TERM, pid) rescue nil }
      @running&.each_value { |t| t.join(6) }
    end

    private

    # In its own process group, so Ctrl-C reaches this process alone and it stops them in order.
    # A native server that crashes is started again, unless it cannot start at all.
    def start(env)
      born = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      pid = Process.spawn(env, @binary, pgroup: true)
      @running[pid] = Thread.new do
        _, status = Process.wait2(pid)
        @running.delete(pid)
        next if @stopping
        if status.exitstatus == 1
          warn "bor: the native server could not start"
          Process.kill(:TERM, Process.pid)
        else
          warn "bor: a native server stopped (#{status}); starting another"
          sleep 1 if Process.clock_gettime(Process::CLOCK_MONOTONIC) - born < 1
          start(env)
        end
      end
    end

    def free_port = TCPServer.open("127.0.0.1", 0) { |s| s.addr[1] }
  end
end
