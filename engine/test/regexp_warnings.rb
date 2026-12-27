class Said
  def write(*texts) = texts.each { |t| STDOUT.write("said: ", t) }
end
$stderr = Said.new
def try(verbose)
  old, $VERBOSE = $VERBOSE, verbose
  p yield
rescue RegexpError, ArgumentError, TypeError => e
  puts "#{e.class}: #{e.message}"
ensure
  $VERBOSE = old
end
[true, false, nil].each do |v|
  p v
  try(v) { Regexp.new("a", :i) }
  try(v) { Regexp.new("a", Object).options }
  try(v) { Regexp.new(/a/, true) }
  try(v) { Regexp.linear_time?(/a/, true) }
  try(v) { Regexp.new("[aa]") }
  try(v) { Regexp.new("[a-a-z]") }
  try(v) { Regexp.new("(?:a*)+") }
  try(v) { Regexp.new("(?:a?)*b[[:alpha:]a-z]") }
  try(v) { Regexp.new("a**") }
  try(v) { Regexp.new("[]") }
  try(v) { Regexp.new("[]a]") }
  try(v) { Regexp.new("[a-\\d]") }
  try(v) { Regexp.new("[-a[b]c]") }
  try(v) { Regexp.new("\\p{Alpha}\\y") }
  try(v) { Regexp.new("a\nb#x", Regexp::EXTENDED).to_s }
  try(v) { /a/n =~ "é" }
  try(v) { /a/n =~ "e" }
end
