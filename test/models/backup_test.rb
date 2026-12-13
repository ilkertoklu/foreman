require "test_helper"

class BackupTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  test "copies the database once a day and keeps a week of copies" do
    Dir.mktmpdir do |directory|
      stub_const(Backup, :DIRECTORY, Pathname(directory)) do
        old = Backup::DIRECTORY.join("old.sqlite3").tap { it.write("") }
        old.utime(8.days.ago.to_time, 8.days.ago.to_time)

        path = Backup.create("today")

        assert_operator path.size, :>, 0
        assert_not old.exist?
        assert_equal accounts(:acme).name, SQLite3::Database.new(path.to_s).get_first_value("SELECT name FROM accounts WHERE id = ?", accounts(:acme).id)
      end
    end
  end
end
