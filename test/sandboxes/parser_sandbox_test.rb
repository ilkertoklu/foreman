require "test_helper"

class ParserSandboxTest < ActiveSupport::TestCase
  READY = %($stdout.sync = true; puts "ready")

  class StoppedFromOutside < ParserSandbox
    def spawn(...)
      super.tap { |process| Thread.new { sleep 0.5; process.kill } }
    end
  end

  test "many short lines are read as fast as they come" do
    lines, failure = sandbox(output_bytes: 16.megabytes).read(%($stdout.write("ready\n" * 2_000_000)), "")

    assert_equal [ 2_000_000, nil ], [ lines.size, failure ]
  end

  test "until it's ready a script hasn't looked at the file: whatever stops it is the machine's, and what it said is told" do
    unreadable = Dir.mktmpdir { failure_of(%(File.binread(ARGV[0]); #{READY}), input: Struct.new(:path).new(it)) }
    assert_failure :machine, "it stopped before it was ready (exit 1)", unreadable
    assert_match "Is a directory", unreadable.said
    assert_failure :machine, "it wrote over 1 MB", failure_of(%($stderr.write("x" * 2_000_000); sleep))

    broken = failure_of(%(require "no-such-reader"))
    assert_failure :machine, "it stopped before it was ready (exit 1)", broken
    assert_equal "-e:1:in 'Kernel#require': cannot load such file -- no-such-reader (LoadError)", broken.said
  end

  test "once it's reading the file, an error is the file's, told by its name alone: a library's message may quote the file" do
    error = failure_of(%(#{READY}; raise ArgumentError, "Unknown filter: SalaryList"))
    assert_failure :file, "it stopped (exit 1)", error
    assert_equal "ArgumentError", error.said
    assert_no_match "SalaryList", error.to_s

    first_line = "-e:1:in '<main>': Unknown filter: (SalaryList)"
    cut = failure_of(%(#{READY}; raise ArgumentError, "Unknown filter: #{"x" * (ParserSandbox::ERROR_BYTES - first_line.bytesize)}(SalaryList) and on"))
    assert_failure :file, "it stopped (exit 1)", cut
    assert_nil cut.said
  end

  test "a script that works the file past its CPU time is the file's; one that runs past its time on the clock is the machine's" do
    assert_failure :file, "it used up its 1 s on a CPU", failure_of(%(#{READY}; loop {}), cpu_time: 1)
    assert_failure :machine, "it ran past 1 s", failure_of(%(#{READY}; sleep), timeout: 1)
  end

  test "a script stopped from outside, as the kernel does when it's short of memory, was stopped for the machine's reasons" do
    failure = StoppedFromOutside.new(cpu_time: 5, memory: 512.megabytes, timeout: 5, output_bytes: 1.megabyte).read(%(#{READY}; sleep), "").last

    assert_failure :machine, "it was stopped by a signal", failure
  end

  test "a script that takes more memory than it may fails to get it, and that's the file's" do
    skip "macOS refuses memory limits; CI runs this on Linux" unless RUBY_PLATFORM.include?("linux")

    assert_failure :file, "it stopped (exit 1)", failure_of(%(#{READY}; taken = "x" * 300_000_000), memory: 100.megabytes)
  end

  test "a script gets the memory it may take on top of what Ruby takes as it starts" do
    skip "macOS refuses memory limits; CI runs this on Linux" unless RUBY_PLATFORM.include?("linux")

    assert_equal [ %w[ ready taken ], nil ], sandbox.read(%(#{READY}; taken = "x" * 300_000_000; puts "taken"), "")
  end

  test "what a script writes to stderr counts toward its output, and it's read as it comes, so the script never waits on it" do
    assert_failure :file, "it wrote over 1 MB", failure_of(%(#{READY}; $stderr.write("x" * 2_000_000); sleep))
    assert_equal [ %w[ ready done ], nil ], sandbox.read(%($stderr.write("x" * 200_000); #{READY}; puts "done"), "")
  end

  test "a script writes no file and gets none of the server's environment" do
    stub_env "FOREMAN_TEST_SECRET" => "sk-secret"

    Dir.mktmpdir do |directory|
      written = File.join(directory, "written")
      lines, failure = sandbox.read(%(#{READY}; puts ENV.key?("FOREMAN_TEST_SECRET"); File.write(#{written.inspect}, "x")), "")

      assert_equal %w[ ready false ], lines
      assert_failure :file, "it stopped (exit 1)", failure
      assert_not File.exist?(written)
    end
  end

  private
    def sandbox(cpu_time: 5, memory: 512.megabytes, timeout: 10, output_bytes: 1.megabyte)
      ParserSandbox.new(cpu_time: cpu_time, memory: memory, timeout: timeout, output_bytes: output_bytes)
    end

    def failure_of(script, input: "", **limits)
      sandbox(**limits).read(script, input).last
    end

    def assert_failure(doing, reason, failure)
      assert_match reason, failure.reason
      assert_equal doing == :machine, failure.machine?, failure.to_s
      assert_match "the #{doing}'s doing", failure.to_s
    end
end
