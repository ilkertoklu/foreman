class Subprocess
  POLL = 0.05
  ERROR_BYTES = 1.kilobyte
  STARVED_SHARE_OF_A_STEP = 0.1
  WALL_CLOCK_PATIENCE = 4
  SIGNALS_FROM_OUTSIDE = %w[ KILL TERM INT HUP QUIT ].map { Signal.list.fetch(it) }
  CLOCK_TICKS = Etc.sysconf(Etc::SC_CLK_TCK)
  USER_AND_SYSTEM_TICKS_AFTER_NAME = [ 11, 12 ]

  Failure = Data.define(:reason, :machine, :said) do
    def initialize(reason:, machine:, said: nil) = super

    def machine? = machine

    def to_s
      [ reason, "the #{machine? ? "machine" : "file"}'s doing", ("it said: #{said}" if said) ].compact.join("; ")
    end
  end

  def initialize(script, startup:, step:, total:, memory:, output_bytes:)
    @script, @startup, @step, @total, @memory, @output_bytes = script, startup, step, total, memory, output_bytes
  end

  def run(input, *arguments)
    pid = reaped = nil
    pipes = []

    with_file(input) do |path|
      2.times { pipes.concat(IO.pipe) }
      output, child_output, errors, child_errors = pipes
      pid = Process.spawn({ "RUBYLIB" => $LOAD_PATH.join(File::PATH_SEPARATOR) }, RbConfig.ruby, "--disable-gems", "-e", @script, *arguments.map(&:to_s),
        in: path, out: child_output, err: child_errors, unsetenv_others: true, pgroup: true, **limits)
      [ child_output, child_errors ].each(&:close)
      lines, failure = watch(pid, output, errors)
      reaped = true
      [ lines, failure ]
    end
  rescue SystemCallError => error
    [ [], Failure.new(reason: "it couldn't run: #{error.message}", machine: true) ]
  ensure
    stop(pid) unless reaped || pid.nil?
    pipes.each { it.close unless it.closed? }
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

    def watch(pid, output, errors)
      lines, buffer, stderr, size = [], +"".b, +"".b, 0
      started = sampled = monotonic
      ready_at = stepped = exited = nil
      memory, resident, cpu, stepped_cpu = 0, 0, 0.0, 0.0
      open = [ output, errors ]
      failed = ->(why, machine, said = nil) do
        Failure.new(reason: "#{why} (#{(monotonic - started).round(1)} s, #{cpu.round(1)} s of it on a CPU, #{memory / 1.megabyte} MB)", machine: machine, said: said)
      end
      given_up = ->(why, machine) do
        status = exited || stop(pid)
        already_dying?(status) ? failed.(*ended(status, ready_at, stderr)) : failed.(why, machine)
      end

      loop do
        exited = Process.wait2(pid, Process::WNOHANG)&.last
        if exited then nil
        elsif open.empty? then sleep POLL / 5
        else IO.select(open, nil, nil, POLL)
        end

        # Looked at before reading, so what it said by then is read before its memory is judged.
        if !exited && monotonic - sampled > POLL
          resident, cpu = memory_and_cpu_time_of(pid) || [ 0, cpu ]
          memory, sampled = [ memory, resident ].max, monotonic
        end

        open.dup.each do |io|
          while (chunk = read_what_has_come(io)).is_a?(String)
            return [ lines, given_up.("it wrote over #{@output_bytes / 1.megabyte} MB", ready_at.nil?) ] if (size += chunk.bytesize) > @output_bytes
            next stderr << chunk.byteslice(0, ERROR_BYTES - stderr.bytesize) if io == errors

            buffer << chunk
            next unless chunk.include?("\n")

            *complete, buffer = buffer.split("\n", -1)
            lines.concat(complete)
            ready_at ||= monotonic
            stepped, stepped_cpu = monotonic, cpu
          end
          open.delete(io) if chunk.nil?
        end

        if exited
          return [ lines, (failed.(*ended(exited, ready_at, stderr)) unless exited.success? && ready_at) ]
        elsif ready_at.nil? && monotonic > started + @startup
          return [ lines, given_up.("it didn't start in #{@startup.to_i} s", true) ]
        elsif ready_at && monotonic > stepped + @step
          return [ lines, given_up.("it made no progress for #{@step.to_i} s", cpu - stepped_cpu <= @step * STARVED_SHARE_OF_A_STEP) ]
        elsif ready_at && monotonic > ready_at + @total * WALL_CLOCK_PATIENCE
          return [ lines, given_up.("it took over #{(@total * WALL_CLOCK_PATIENCE).to_i} s", true) ]
        elsif resident > @memory
          return [ lines, given_up.("it took over #{@memory / 1.megabyte} MB", ready_at.nil?) ]
        elsif ready_at && cpu > @total
          return [ lines, given_up.("it worked over #{@total.to_i} s on a CPU", false) ]
        end
      end
    end

    # Ruby catches SIGCHLD without SA_RESTART, and macOS interrupts a read waiting on the pipe while the script writes to it.
    # Read again at once: once the script has exited, what isn't read now is never read.
    def read_what_has_come(io)
      io.read_nonblock(64.kilobytes, exception: false)
    rescue Errno::EINTR
      retry
    end

    def ended(status, ready, stderr)
      how = status.signaled? ? "SIG#{Signal.signame(status.termsig)}" : "exit #{status.exitstatus}"

      if ready.nil?
        [ "it stopped before it was ready (#{how})", true, library_that_failed_to_load(stderr) ]
      elsif status.termsig.in?(SIGNALS_FROM_OUTSIDE)
        [ "it was stopped from outside (#{how})", true ]
      else
        [ "it stopped (#{how})", false, error_class_without_its_message(stderr) ]
      end
    end

    def library_that_failed_to_load(stderr)
      stderr.dup.force_encoding(Encoding::UTF_8).scrub.lines.grep_v(/\A\s+from /).join.squish.presence
    end

    def error_class_without_its_message(stderr)
      stderr[/^\S+:\d+:in .*\(([A-Z]\w*(?:::[A-Z]\w*)*)\)\n/, 1]
    end

    def stop(pid)
      kill_group_or_its_lone_process(pid)
      Process.wait2(pid).last
    rescue Errno::ESRCH, Errno::ECHILD
    end

    def already_dying?(status)
      status&.signaled? && status.termsig != Signal.list.fetch("KILL")
    end

    def kill_group_or_its_lone_process(pid)
      Process.kill(:KILL, -pid)
    rescue Errno::EPERM
      Process.kill(:KILL, pid)
    end

    def limits
      limits = { rlimit_core: 0, rlimit_cpu: (@startup + @total).to_i, rlimit_fsize: 0 }
      limits[:rlimit_as] = @memory * 4 if RUBY_PLATFORM.include?("linux")
      limits
    end

    def memory_and_cpu_time_of(pid)
      if File.exist?("/proc/#{pid}/stat")
        kilobytes = File.read("/proc/#{pid}/status")[/^VmRSS:\s+(\d+)/, 1]
        ticks = File.read("/proc/#{pid}/stat").rpartition(")").last.split.values_at(*USER_AND_SYSTEM_TICKS_AFTER_NAME).sum(&:to_i)
        [ kilobytes.to_i.kilobytes, ticks.fdiv(CLOCK_TICKS) ]
      else
        kilobytes, time = IO.popen([ "ps", "-o", "rss=", "-o", "time=", "-p", pid.to_s ], err: File::NULL, &:read).split
        [ kilobytes.to_i.kilobytes, time.split(":").map(&:to_f).inject { |seconds, part| seconds * 60 + part } ] if time
      end
    rescue Errno::ENOENT, Errno::ESRCH
      nil
    end

    def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
end
