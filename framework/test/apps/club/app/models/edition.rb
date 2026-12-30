# Which edition of its own code a page is made by, for the keys of what is kept.
module Edition
  BY_PAGE = Concurrent::Map.new

  module_function

  def for(controller_path)
    key = controller_path.to_s
    BY_PAGE.compute_if_absent(key) { digest(files_of(key)) }
  end

  def shared = @shared ||= digest(Dir.glob(File.join(Rails.root.to_s, "app/views/layouts/*")).sort)

  def files_of(key)
    root = Rails.root.to_s
    [ "app/controllers/#{key}_controller.rb", "app/views/#{key}/**/*" ].flat_map { |pattern| Dir.glob(File.join(root, pattern)) }.select { |path| File.file?(path) }.sort
  end

  def digest(files)
    made = Digest::SHA256.new
    files.each { |path| made << path.delete_prefix("#{Rails.root}/") << File.binread(path) }
    made.hexdigest[0, 16]
  end
end
