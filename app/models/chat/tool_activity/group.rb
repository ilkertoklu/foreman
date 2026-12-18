class Chat::ToolActivity::Group
  attr_reader :name, :line, :calls

  def initialize(name, line:, calls:, running:)
    @name, @line, @calls, @running = name, line, calls, running
  end

  def running? = @running
  def busy? = line&.busy? || false
  def single? = line.nil? && calls.one?
  def says_withheld? = line.present? && line.withheld? && !line.busy?

  def calls_beside_the_line
    calls - line&.calls.to_a
  end

  def face
    return unless running?

    working = calls.select { it.result.nil? && !Decision.new(it).denied? }
    working -= line.calls if line && !busy?
    Agent::Face.at_work(working.last.name) if working.any?
  end
end
