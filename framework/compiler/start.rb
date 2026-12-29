require "json"
require_relative "facts"

# start.rb FILE: run by the server at its start, in the app's folder and with the server's environment. Writes the
# answers to standard output, which is a pipe to the compiled program, and nothing else there.
out = $stdout.dup
out.binmode
$stdout.reopen($stderr)
data = JSON.parse(File.read(ARGV[0]))
reply = begin
  ENV["BOR_SERVING"] = "1"
  require_relative "build"
  Bor::Facts.reply(Bor::App.new(Dir.pwd), data)
rescue Exception => e # rubocop:disable Lint/RescueException
  # Not the message: it may quote a value.
  Bor::Facts.off(data["id"], "the facts could not be worked out (#{e.class} at #{e.backtrace&.first.to_s.sub(Dir.pwd + "/", "")})")
end
out.write(reply)
out.close
exit!(0)
