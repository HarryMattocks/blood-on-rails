# Redefining Integer#< or Array#each/reject must not hang process teardown in Kernel#__finish.
at_exit { puts "exit_ok" }
class Integer
  alias __orig_lt <
  def <(o)
    !__orig_lt(o)
  end
end
puts (1 < 2)
puts (2 < 1)
