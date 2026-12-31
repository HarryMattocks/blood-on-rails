# How each language picks the form of a text for a number.
{
  fr: { i18n: { plural: { keys: %i[one other], rule: ->(n) { n >= 0 && n < 2 ? :one : :other } } } },
  ar: { i18n: { plural: { keys: %i[zero one two few many other], rule: lambda { |n|
    if n == 0 then :zero elsif n == 1 then :one elsif n == 2 then :two
    elsif (3..10).cover?(n % 100) then :few elsif (11..99).cover?(n % 100) then :many else :other end
  } } } }
}
