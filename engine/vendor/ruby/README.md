Taken unchanged from Ruby 3.3.10, <https://github.com/ruby/ruby>: `missing/dtoa.c` (David M. Gay, Lucent Technologies)
and `vsnprintf.c` (the University of California, Berkeley, and Mib Software). Each file carries its own licence at the top.
`COPYING` and `BSDL` are Ruby's own terms, which cover the parts of `../../c/` adapted from Ruby.

`regenc.*`, `regint.h`, `encindex.h`, `enc/` and `include/` are unchanged too. `transcode.c` is Ruby's without the parts
that deal in Ruby objects, and `trans/` is what Ruby's own generator makes of `enc/trans`, with the tables packed into
`tables.bin`. `update.rb RUBY_SOURCE` copies and writes all of these.
