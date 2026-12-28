# C extensions: see docs/C-EXTENSIONS.md.
class << RubyVM::FrozenCore
  # Loads the file and calls its Init function, which has the file's name up to the first dot.
  def __run_extension(path)
    # All encodings, and the ways between them, are built in.
    return if path.start_with?("#{@own_dirs[1]}/enc/")

    name = File.basename(path)
    name = name[0, name.index(".") || name.size]
    done = __open(path, "Init_#{name}")
    return if done == true

    done += " (compiled for CRuby: run `bor build` to compile it for Blood)" if done.start_with?("incompatible library version")
    raise LoadError, "#{done} - #{path}"
  end
end

class Thread
  # For rb_thread_local_aref of the running thread.
  def __c_locals = __now_fiber.__locals
end
