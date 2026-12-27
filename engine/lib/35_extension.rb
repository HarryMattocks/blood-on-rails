# C extensions: see docs/C-EXTENSIONS.md.
class << RubyVM::FrozenCore
  # Loads the file and calls its Init function, which has the file's name up to the first dot.
  def __run_extension(path)
    name = File.basename(path)
    name = name[0, name.index(".") || name.size]
    done = __open(path, "Init_#{name}")
    raise LoadError.new("#{done} - #{path}", path: path) unless done == true
  end
end
