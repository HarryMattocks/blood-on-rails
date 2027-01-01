# A list of articles of its own, filled one by one (Array's own initialize makes it empty), as a gem's list of parts is.
class Article::Stack < Array
  def titles = map(&:title)
  def top = Top.new(self)

  # The same articles, as a list of another kind made from the first.
  class Top < Article::Stack
    def first_title = first&.title
  end
end
