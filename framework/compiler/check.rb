require_relative "build"

# check.rb APP [--all]: which routes compile, and what keeps the others with the engine. Run with the app's own bundle.
# Nothing is written.
module Bor
  class Check
    def initialize(dir, all: false) = (@dir = dir; @all = all)

    def run
      build = Build.new(App.new(@dir))
      build.source
      done, left = build.table.map(&:first), build.skipped
      total = done.size + left.size
      puts "#{done.size} of #{total} routes compile to Blood. The engine answers the other #{left.size}."
      if @all
        done.each { puts "  compiled  #{_1}  #{_1.controller}##{_1.action}" }
        left.each { |r, e| puts "  engine    #{r}  #{r.controller}##{r.action}: #{e.message} (#{e.at})" }
      elsif left.any?
        puts "What keeps them with the engine, most frequent first:"
        left.group_by { |_, e| [e.message.gsub(/\s+/, " "), e.at] }.sort_by { |_, rs| -rs.size }.each do |(why, at), rs|
          puts "#{rs.size.to_s.rjust(5)}  #{why}  (#{at})  for instance #{rs[0][0]}"
        end
        puts "bor check --all lists every route."
      end
      true
    end
  end
end

if $0 == __FILE__
  dir = ARGV.find { !_1.start_with?("-") } || "."
  Bor::Check.new(dir, all: ARGV.include?("--all")).run
end
