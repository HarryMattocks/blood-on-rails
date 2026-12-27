# C extensions: see docs/C-EXTENSIONS.md.
class << RubyVM::FrozenCore
  # Loads the file and calls its Init function, which has the file's name up to the first dot.
  def __run_extension(path)
    name = File.basename(path)
    name = name[0, name.index(".") || name.size]
    done = __open(path, "Init_#{name}")
    raise LoadError, "#{done} - #{path}" unless done == true
  end
end

class Thread
  # For rb_thread_local_aref of the running thread.
  def __c_locals = __now_fiber.__locals
end
