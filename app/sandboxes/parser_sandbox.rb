class ParserSandbox < MXC::Sandbox
  ERROR_BYTES = 1.kilobyte
  EXTENSIONS = $LOAD_PATH.flat_map { Dir[File.join(it, "**", "*.#{RbConfig::CONFIG["DLEXT"]}")] }
  LIBVIPS = Vips.ffi_libraries.map(&:name).select { File.exist?(it) }

  Failure = Data.define(:reason, :machine, :said) do
    def initialize(reason:, machine:, said: nil) = super

    def machine? = machine

    def to_s
      [ reason, "the #{machine? ? "machine" : "file"}'s doing", ("it said: #{said}" if said) ].compact.join("; ")
    end
  end

  # Linux's memory limit counts all a process maps to write in, and Ruby maps a cache of hundreds of MB as it starts,
  # touched or not (or does without it under a lower limit): a script's own memory comes on top of that.
  RUBY_AT_START = if RUBY_PLATFORM.include?("linux")
    IO.popen({}, [ RbConfig.ruby, "--disable-gems", "-e", 'print File.read("/proc/self/status")[/^VmData:\s*(\d+)/, 1]' ], unsetenv_others: true, &:read).to_i.kilobytes
  end

  # Bubblewrap refuses to start on a path that doesn't exist, and a gem may list a load path it doesn't ship.
  LOAD_PATHS = $LOAD_PATH.select { File.directory?(it) }

  # On macOS libraries_of grants what libvips loads but not libvips itself.
  readable RbConfig::CONFIG["prefix"], *LOAD_PATHS, *LIBVIPS.map { File.realpath(it) }
  libraries_of(*EXTENSIONS, *LIBVIPS)
  env "RUBYLIB" => LOAD_PATHS.join(File::PATH_SEPARATOR)
  priority :low

  def initialize(cpu_time:, memory:, timeout:, output_bytes:)
    super(timeout: timeout, limits: { cpu_time: cpu_time, **({ memory: RUBY_AT_START + memory } if RUBY_AT_START) })
    @output_bytes = output_bytes
  end

  def read(script, input, *arguments)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    with_file(input) do |path|
      result, wrote_too_much = ruby(script, path, *arguments)
      *lines, _unfinished = result.stdout.b.split("\n", -1)
      took = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      [ lines, failure_of(result, ready: lines.first == "ready", wrote_too_much: wrote_too_much, took: took) ]
    end
  rescue MXC::Error => error
    [ [], Failure.new(reason: "it couldn't run: #{error.message}", machine: true) ]
  end

  private
    def with_file(input)
      if input.respond_to?(:path)
        yield input.path
      else
        Tempfile.create("input", binmode: true) do |file|
          file.write(input)
          file.flush
          yield file.path
        end
      end
    end

    def ruby(script, path, *arguments)
      process = dup.with_readable(path).spawn(RbConfig.ruby, "--disable-gems", "-e", script, path, *arguments.map(&:to_s))
      written = 0
      process.each { |chunk| process.kill if (written += chunk.content.bytesize) > @output_bytes }
      [ process.wait, written > @output_bytes ]
    end

    def failure_of(result, ready:, wrote_too_much:, took:)
      failed = ->(why, machine, said = nil) do
        Failure.new(reason: "#{why} (#{took.round(1)} s, #{result.cpu_time.round(1)} s of it on a CPU)", machine: machine, said: said)
      end
      stderr = result.stderr.b.byteslice(0, ERROR_BYTES)

      if result.timed_out?
        failed.("it ran past #{timeout.to_i} s", true)
      elsif result.limit_exceeded
        failed.("it used up its #{limits.fetch(:cpu_time).to_i} s on a CPU", false)
      elsif wrote_too_much
        failed.("it wrote over #{@output_bytes / 1.megabyte} MB", !ready)
      elsif killed?(result)
        failed.("it was stopped by a signal", true)
      elsif !ready
        failed.("it stopped before it was ready (exit #{result.exit_code})", true, library_that_failed_to_load(stderr))
      elsif !result.success?
        failed.("it stopped (exit #{result.exit_code})", false, error_class_without_its_message(stderr))
      end
    end

    # A sandbox can't tell a crash from the kernel stopping it when the machine is short of memory: macOS reports
    # either as -1, Linux as 128 plus the signal. Both are taken for the machine's, so a file is never blamed for it.
    def killed?(result)
      result.exit_code.negative? || result.exit_code > 128
    end

    def library_that_failed_to_load(stderr)
      stderr.dup.force_encoding(Encoding::UTF_8).scrub.lines.grep_v(/\A\s+from /).join.squish.presence
    end

    def error_class_without_its_message(stderr)
      stderr[/^\S+:\d+:in .*\(([A-Z]\w*(?:::[A-Z]\w*)*)\)\n/, 1]
    end
end
