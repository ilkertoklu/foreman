module SendOrder
  def self.now
    Process.clock_gettime(Process::CLOCK_REALTIME, :microsecond)
  end
end
