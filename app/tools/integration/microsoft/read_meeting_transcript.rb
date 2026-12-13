class Integration::Microsoft::ReadMeetingTranscript < Integration::Microsoft::Tool
  include Calendar

  CUE = /^(\d{2}:\d{2}:\d{2})\.\d+ --> [^\n]*\n<v ([^>]+)>(.*?)<\/v>/m

  def self.title = "Read meeting transcript"

  description "Reads the transcript of a finished Teams meeting, with who said what; use it to write notes, summaries and to-dos. " \
    "A transcript exists only if someone started one during the meeting."
  parameter :event_id, description: "Event id from list_events"

  def read_only? = true

  def execute(event_id:)
    event = graph.get("me/events/#{escape(event_id)}", "$select" => "subject,start,end,onlineMeeting,webLink")
    join_url = event.dig("onlineMeeting", "joinUrl") or refuse "#{event["subject"]} isn't a Teams meeting, so it has no transcript"

    meeting = graph.get("me/onlineMeetings", "$filter" => "JoinWebUrl eq '#{join_url.gsub("'", "''")}'").fetch("value").first
    refuse "#{event["subject"]} wasn't found in Teams; the meeting may have expired" unless meeting

    transcripts = transcript_graph.get("me/onlineMeetings/#{escape(meeting["id"])}/transcripts").fetch("value").sort_by { it["createdDateTime"].to_s }
    refuse "#{event["subject"]} has no transcript; maybe nobody started one during the meeting" if transcripts.empty?

    text = transcripts.map { transcript_text(meeting["id"], it["id"]) }.join("\n\n")
    "#{event["subject"]}, #{event_time(event)} — #{event["webLink"]}\n\n#{text}"
  rescue Integration::Microsoft::Authorization::ConsentRequired
    refuse "To read meeting transcripts, the company's Microsoft 365 admin needs to give Foreman permission to read them " \
      "(OnlineMeetingTranscript.Read.All)."
  end

  private
    def transcript_graph
      @transcript_graph ||= graph.with_scope(Integration::Microsoft::Authorization::TRANSCRIPTS)
    end

    def transcript_text(meeting_id, transcript_id)
      path = "me/onlineMeetings/#{escape(meeting_id)}/transcripts/#{escape(transcript_id)}/content"
      one_line_per_speaker_turn(transcript_graph.text(path, accept: "text/vtt"))
    rescue Integration::Microsoft::Error => error
      case error.data.to_h.dig("innerError", "code")
      when "SpeakerAttributionNotAllowed"
        "[The company's settings left the speakers' names out of this transcript.]\n#{transcript_graph.text(path, accept: "application/vnd.microsoft.graph.transcript+text").strip}"
      when "GraphAccessToTranscriptsDisabled"
        refuse "The company's Teams settings don't let apps read transcripts; an admin can turn this on in the Teams admin center."
      else
        raise
      end
    end

    def one_line_per_speaker_turn(vtt)
      vtt.scan(CUE).chunk_while { |previous, cue| previous[1] == cue[1] }.map do |turn|
        "[#{turn.first[0]}] #{turn.first[1]}: #{turn.map { it[2].squish }.join(" ")}"
      end.join("\n")
    end
end
