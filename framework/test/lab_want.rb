# lab_want.rb FILE: what CRuby gives for each case of FILE, in the lines lab.rb's program prints.
load ARGV[0]
def lab_text(v)
  case v
  when nil then "nil"
  when Symbol then ":#{v}"
  when Array then "[#{v.map { lab_text(_1) }.join(", ")}]"
  when Hash then "{#{v.map { |k, x| "#{lab_text(k)}=>#{lab_text(x)}" }.join(", ")}}"
  when Set then lab_text(v.to_a)
  else v.to_s end
end
Lab.singleton_methods(false).grep(/\Acase_\d+\z/).sort_by { _1.to_s[/\d+/].to_i }.each do |n|
  v = begin; lab_text(Lab.send(n)); rescue StandardError; "raise"; end
  puts "#{n.to_s[/\d+/]} #{v}"
end
