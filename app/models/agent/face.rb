module Agent::Face
  SIZES = [ 16, 32, 48 ].freeze
  SIZES_WITH_ROOM_FOR_A_PROP = [ 32, 48 ].freeze
  PITCH = 24

  WORK = { search: :searching, read: :reading, write: :typing }.freeze
  WRITES = %w[ create write draft compose add update append insert edit save send post reply upload remember ].freeze

  extend self

  def prop?(state)
    Drawing::FRAMES.fetch(state).any? { it[:prop] }
  end

  def reel(state, wide:)
    frames = Drawing::FRAMES.fetch(state).each_index.map { "#{state}-#{it + 1}#{"-wide" if wide && prop?(state)}" }
    state == :calm ? [ *frames, "peeking-1" ] : frames
  end

  def width(size, prop:)
    raise ArgumentError, "agent face at #{size} px#{" with a prop" if prop}" unless (prop ? SIZES_WITH_ROOM_FOR_A_PROP : SIZES).include?(size)

    columns(wide: prop) * size / Drawing::HEIGHT
  end

  def columns(wide:)
    wide ? Drawing::WIDE : Drawing::WIDTH
  end

  def at_work(tool_name)
    WORK.fetch(work_of(tool_name.to_s), :pondering)
  end

  def of_run(run, timeline:, yours:)
    if run.waiting_for_approval? then yours ? :expecting : :calm
    elsif run.responding? then at_work(timeline.running_call&.name)
    elsif run.failed? then :failed
    elsif timeline.stopped? then :paused
    else :done
    end
  end

  def of_agent(agent, waiting_on_you:)
    if agent.paused? then :paused
    elsif waiting_on_you then :expecting
    elsif agent.last_run&.responding? then :pondering
    elsif agent.last_run&.failed? then :failed
    else :calm
    end
  end

  private
    def work_of(tool_name)
      tool_name.underscore.split(/[^a-z]+/).each do |word|
        return :search if Chat::ToolActivity::SEARCHES.include?(word)
        return :read if Chat::ToolActivity::READS.include?(word)
        return :write if WRITES.include?(word)
      end
      nil
    end
end
