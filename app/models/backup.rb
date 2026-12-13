class Backup
  DIRECTORY = Rails.root.join("storage/backups")
  KEPT_FOR = 7.days

  def self.create(name = Time.current.strftime("%Y-%m-%d"))
    DIRECTORY.mkpath
    path = DIRECTORY.join("#{name}.sqlite3")

    ActiveRecord::Base.connection.execute("VACUUM INTO #{ActiveRecord::Base.connection.quote(path.to_s)}") unless path.exist?
    DIRECTORY.glob("*.sqlite3").select { it.mtime.before?(KEPT_FOR.ago) }.each(&:delete)
    path
  end
end
