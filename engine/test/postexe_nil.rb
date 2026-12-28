# END { ... } registers an at_exit hook and evaluates to nil (not a Proc).
val = begin
  END { puts "postexe_ran" }
end
p val
