Prism 2.3.0, the Ruby parser (https://github.com/ruby/prism), from the `prism` gem on rubygems.org
(sha256 1a12f07cfc8627ae13036759d3b02347752badaadd596a2e98b88d12f38d3ad3). MIT licence, see LICENSE.md.

Only `src/`, the C headers in `include/`, and `config.yml`, unchanged but for `pm_heredoc_update_common_whitespace` in
`src/prism.c`, which measures the lines of a `<<~` heredoc as CRuby 3.3 does. `c/prism.c` is the engine's way in, and
`ruby prism.rb` writes `src/prism.blood` from `config.yml`.
