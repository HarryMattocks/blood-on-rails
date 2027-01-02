# A question the app adds to every text: whether it is said in capitals (letters of any script), and nothing else.
class String
  def shouty? = match?(/\A\p{Lu}[\p{Lu}\p{Zs}!]*\z/u)
end
