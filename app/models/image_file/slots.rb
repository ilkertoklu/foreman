class ImageFile::Slots
  POLL = 0.1

  attr_reader :count

  def initialize(count, directory:)
    raise ArgumentError, "A machine needs at least one slot, not #{count}" unless count.positive?

    @count, @directory = count, Pathname(directory)
  end

  def hold(wait:)
    if (file = take || take_within(wait))
      begin
        yield
      ensure
        file.close
      end
    end
  end

  private
    def take_within(wait)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + wait

      loop do
        if (file = take) then return file
        elsif Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline then return
        end
        sleep POLL
      end
    end

    def take
      FileUtils.mkdir_p(@directory)

      @count.times do |index|
        file = File.open(@directory.join("#{index}.lock"), File::RDWR | File::CREAT, 0o600)
        return file if file.flock(File::LOCK_EX | File::LOCK_NB)
        file.close
      end
      nil
    end
end
