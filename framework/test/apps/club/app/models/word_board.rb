# What a process keeps for itself in an object a constant holds: counts by word, the last three words asked, the words
# seen, and the last note as a Data; a lock around the changes, as a server with threads has it.
class WordBoard
  Note = Data.define(:word, :count)

  def initialize
    @lock = Mutex.new
    @counts = {}
    @asked = []
    @seen = Set.new
    @last = nil
  end

  def note(word)
    @lock.synchronize do
      @counts[word] = (@counts[word] || 0) + 1
      @asked << word
      @asked.shift while @asked.size > 3
      @seen << word
      @last = Note.new(word: word, count: @counts[word])
    end
  end

  def clear = @lock.synchronize { @counts.clear; @asked.clear }

  def said = "#{@counts.map { |k, v| "#{k}=#{v}" }.join(",")} | #{@asked.join("/")} | #{@seen.size} seen | #{@last ? "#{@last.word}:#{@last.count}" : "none"}"

  INSTANCE = new
end
