# Ractor corners: per-Ractor stdio objects, un-shareable define_method Proc, and NameError copy rejection.
Warning[:experimental] = false

# 1. Per-Ractor $stdin/$stdout/$stderr are distinct IO objects on the same fd with autoclose=false.
r = Ractor.new do
  [$stdin, $stdout, $stderr].map { |io| [io.class, io.object_id, io.fileno, io.autoclose?] }
end
main_ids = [$stdin, $stdout, $stderr].map(&:object_id)
sub = r.take
p [:stdio_distinct, main_ids.zip(sub).map { |mid, (cls, oid, fd, ac)| [cls, mid != oid, fd, ac] }]

# 2. Calling a method defined with an un-shareable Proc from another Ractor raises RuntimeError.
str = +"foo"
define_method(:__ractor_buggy) { |i| str << i.to_s }
res = begin
  Ractor.new { __ractor_buggy(10) }.take
rescue Ractor::RemoteError => e
  [e.cause.class, e.cause.message]
end
p [:define_method_unshareable, res]

# 3. Sending a NameError across Ractors raises TypeError.
err = begin
  "".freeze.no_such_method_xyz
rescue => e
  e
end
res2 = begin
  Ractor.new {} << err
  :sent
rescue TypeError
  :type_error
end
p [:name_error_send, res2]
