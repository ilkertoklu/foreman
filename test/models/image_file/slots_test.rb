require "test_helper"

class ImageFile::SlotsTest < ActiveSupport::TestCase
  setup do
    @directory = Dir.mktmpdir("image_file_slots")
    @slots = ImageFile::Slots.new(1, directory: @directory)
  end

  teardown { FileUtils.remove_entry(@directory) }

  test "a slot another process holds keeps the machine at its limit" do
    holder = hold_slot_in_another_process

    assert_nil @slots.hold(wait: 0.3) { :read }
  ensure
    stop holder
  end

  test "a slot comes free when the process holding it dies, however it dies" do
    holder = hold_slot_in_another_process
    Process.kill(:KILL, holder)
    Process.wait(holder)

    assert_equal :read, @slots.hold(wait: 1) { :read }
  end

  test "a reader waits for a slot to come free, one at a time" do
    started, finish = Queue.new, Queue.new

    first = Thread.new { @slots.hold(wait: 0) { started << :first; finish.pop } }
    assert_equal :first, started.pop
    second = Thread.new { @slots.hold(wait: 5) { started << :second; finish.pop } }
    Thread.pass until second.stop?
    assert started.empty?, "the second waits while the first holds the only slot"

    finish << :done
    assert_equal :second, started.pop
    finish << :done
    assert_equal [ :done, :done ], [ first.value, second.value ]
  end

  test "a machine has at least one slot" do
    assert_raises(ArgumentError) { ImageFile::Slots.new(0, directory: @directory) }
  end

  private
    def hold_slot_in_another_process
      reader, writer = IO.pipe
      pid = Process.spawn(RbConfig.ruby, "-e", <<~RUBY, out: writer)
        file = File.open(#{File.join(@directory, "0.lock").inspect}, File::RDWR | File::CREAT)
        file.flock(File::LOCK_EX)
        puts "held"
        $stdout.flush
        sleep
      RUBY
      writer.close
      assert_equal "held\n", reader.gets
      pid
    ensure
      reader&.close
    end

    def stop(pid)
      Process.kill(:KILL, pid)
      Process.wait(pid)
    rescue Errno::ESRCH, Errno::ECHILD
    end
end
