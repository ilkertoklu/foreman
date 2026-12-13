require "test_helper"

class SubprocessTest < ActiveSupport::TestCase
  READY = %($stdout.sync = true; puts "ready")

  test "a script that exits just as it's stopped is waited for, not raised over" do
    pids = noticing_no_exit { assert_failure :machine, "it didn't start in 1 s", failure_of("", startup: 1) }

    assert_raises(Errno::ECHILD) { Process.wait(pids.sole) }
  end

  test "many short lines are read as fast as they come, not each by moving all after it" do
    lines, failure = Subprocess.new(%($stdout.write("ready\n" * 2_000_000)), startup: 5, step: 5, total: 5, memory: 512.megabytes, output_bytes: 16.megabytes).run("")

    assert_equal [ 2_000_000, nil ], [ lines.size, failure ]
  end

  test "until it's ready a script hasn't looked at the file: whatever stops it is the machine's, and what it said is told" do
    assert_failure :machine, "it couldn't run: No such file or directory", failure_of("", input: Struct.new(:path).new("/nonexistent/input"))
    assert_failure :machine, "it didn't start in 1 s", failure_of("sleep", startup: 1)
    assert_failure :machine, "it wrote over 1 MB", failure_of(%($stderr.write("x" * 2_000_000); sleep))

    broken = failure_of(%(require "no-such-reader"))
    assert_failure :machine, "it stopped before it was ready (exit 1)", broken
    assert_equal "-e:1:in 'Kernel#require': cannot load such file -- no-such-reader (LoadError)", broken.said
  end

  test "once it's reading the file, an error or a crash is the file's, and an error is told by its name alone: a library's message may quote the file" do
    error = failure_of(%(#{READY}; raise ArgumentError, "Unknown filter: SalaryList"))
    assert_failure :file, "it stopped (exit 1)", error
    assert_equal "ArgumentError", error.said
    assert_no_match "SalaryList", error.to_s

    first_line = "-e:1:in '<main>': Unknown filter: (SalaryList)"
    cut = failure_of(%(#{READY}; raise ArgumentError, "Unknown filter: #{"x" * (Subprocess::ERROR_BYTES - first_line.bytesize)}(SalaryList) and on"))
    assert_failure :file, "it stopped (exit 1)", cut
    assert_nil cut.said

    %i[ SEGV XFSZ XCPU ].each { assert_failure :file, "it stopped (SIG#{it})", failure_of(%(#{READY}; Process.kill(:#{it}, $$); sleep)) }
    assert_failure :file, "it took over 100 MB", failure_of(%(#{READY}; taken = "x" * 300_000_000; sleep), memory: 100.megabytes)
  end

  test "what a script said before its memory was looked at is read before the memory is judged, however late the watcher gets to reading" do
    Dir.mktmpdir do |dir|
      go, said = File.join(dir, "go"), File.join(dir, "said")
      subprocess = Subprocess.new(%($stdout.sync = true; sleep 0.01 until File.exist?(ARGV[0]); puts "ready"; File.open(ARGV[1], "w") { }; sleep),
        startup: 5, step: 5, total: 5, memory: 100.megabytes, output_bytes: 1.megabyte)
      subprocess.define_singleton_method(:memory_and_cpu_time_of) do |pid|
        FileUtils.touch(go)
        sleep 0.01 until File.exist?(said) || Process.wait2(pid, Process::WNOHANG)
        [ 101.megabytes, 0.0 ]
      end

      assert_failure :file, "it took over 100 MB", subprocess.run("", go, said).last
    end
  end

  test "a read the system interrupts is read again, even when the script has already exited, not taken for a script that couldn't run" do
    pipe, wait2 = IO.method(:pipe), Process.method(:wait2)
    IO.define_singleton_method(:pipe) do
      pipe.().each { |io| io.define_singleton_method(:read_nonblock) { |*| singleton_class.remove_method(:read_nonblock); raise Errno::EINTR } }
    end
    Process.define_singleton_method(:wait2) { |pid, _flags = 0| wait2.(pid) }

    assert_equal [ %w[ ready done ], nil ], Subprocess.new(%(#{READY}; puts "done"), startup: 5, step: 5, total: 5, memory: 512.megabytes, output_bytes: 1.megabyte).run("")
  ensure
    IO.define_singleton_method(:pipe, pipe)
    Process.define_singleton_method(:wait2, wait2)
  end

  test "a script stopped from outside, as the kernel does when it's short of memory, was stopped for the machine's reasons" do
    %i[ KILL TERM ].each { assert_failure :machine, "it was stopped from outside (SIG#{it})", failure_of(%(#{READY}; Process.kill(:#{it}, $$); sleep)) }
  end

  test "a step that runs out of time is the file's when the script was working on it, and the machine's when it hardly had a CPU" do
    stub_const(Subprocess, :STARVED_SHARE_OF_A_STEP, 0.01) do
      assert_failure :file, "it made no progress for 1 s", failure_of(%(#{READY}; loop {}), step: 1)
    end
    stub_const(Subprocess, :STARVED_SHARE_OF_A_STEP, 0.5) do
      assert_failure :machine, "it made no progress for 1 s", failure_of(%(#{READY}; sleep), step: 1)
    end
  end

  test "the total counts the script's time on a CPU, so one a busy machine keeps waiting has longer on the clock" do
    stub_const(Subprocess, :WALL_CLOCK_PATIENCE, 1_000) do
      assert_failure :file, "it worked over 1 s on a CPU", failure_of(%(#{READY}; loop { puts 1; 100_000.times { } }), step: 1.minute, total: 1)
    end

    assert_failure :machine, "it took over 2 s", failure_of(%(#{READY}; loop { puts 1; sleep 0.05 }), total: 0.5)
  end

  test "what a script writes to stderr counts toward its output, and it's read as it comes, so the script never waits on it" do
    assert_failure :file, "it wrote over 1 MB", failure_of(%(#{READY}; $stderr.write("x" * 2_000_000); sleep), output_bytes: 1.megabyte)
    assert_equal [ %w[ ready done ], nil ], Subprocess.new(%($stderr.write("x" * 200_000); #{READY}; puts "done"), startup: 5, step: 5, total: 5, memory: 512.megabytes, output_bytes: 1.megabyte).run("")
  end

  private
    def failure_of(script, input: "", startup: 5, step: 5, total: 5, memory: 512.megabytes, output_bytes: 1.megabyte)
      Subprocess.new(script, startup: startup, step: step, total: total, memory: memory, output_bytes: output_bytes).run(input).last
    end

    def noticing_no_exit
      wait2, pids = Process.method(:wait2), []
      Process.define_singleton_method(:wait2) do |pid, flags = 0|
        if flags == Process::WNOHANG
          pids << pid
          sleep 0.01 until IO.popen([ "ps", "-o", "stat=", "-p", pid.to_s ], &:read).start_with?("Z")
          nil
        else
          wait2.(pid, flags)
        end
      end
      yield
      pids.uniq
    ensure
      Process.define_singleton_method(:wait2, wait2)
    end

    def assert_failure(doing, reason, failure)
      assert_match reason, failure.reason
      assert_equal doing == :machine, failure.machine?, failure.to_s
      assert_match "the #{doing}'s doing", failure.to_s
    end
end
