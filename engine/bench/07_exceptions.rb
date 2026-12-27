# Exceptions: begin/rescue fast path (no raise) and raised/rescued loop.
class MyErr < StandardError; end

def safe_op(x)
  begin
    x + 1
  rescue MyErr
    -1
  end
end

def fail_op(x)
  begin
    raise MyErr, "boom"
  rescue MyErr
    x
  end
end

s1 = 0
i = 0
while i < 500_000
  s1 += safe_op(i)
  i += 1
end

s2 = 0
i = 0
while i < 50_000
  s2 += fail_op(i)
  i += 1
end

puts [s1, s2].join(",")
