module Chat::Broadcasting
  extend ActiveSupport::Concern

  def current_state_for(viewer)
    in_send_order { render_partial("chats/current_state", chat: self, viewer: viewer, sent_at: @sent_at) }
  end

  def queue_stream_for(viewer)
    in_send_order do
      Turbo::StreamsChannel.turbo_stream_action_tag :replace, target: [ self, :queue ],
        template: render_partial("chats/queue", chat: self, viewer: viewer), **in_order
    end
  end

  def broadcast_run
    in_send_order do
      each_run_follower do |follower, html|
        broadcast_replace_to [ agent, :runs, follower ], attributes: in_order(method: :morph), html: html
        broadcast_agent_titles_to follower
      end
    end
  end

  def broadcast_run_started
    in_send_order do
      each_run_follower do |follower, html|
        broadcast_prepend_to [ agent, :runs, follower ], target: "runs", attributes: in_order, html: html
        broadcast_agent_titles_to follower
      end
    end
  end

  def broadcast_title
    in_send_order do
      streams = [ [ self, :messages ], ([ self, :messages, :guests ] if shown_to_guests?) ].compact
      html = render_partial("chats/title", chat: self)

      streams.each do |stream|
        broadcast_replace_to stream, target: [ self, :title ], attributes: in_order, html: html
        broadcast_update_to stream, target: [ self, :jump_panel_title ], attributes: in_order, html: ERB::Util.html_escape(display_title)
        broadcast_update_to stream, targets: "head title", attributes: in_order, html: ERB::Util.html_escape("#{display_title} · #{account.name}")
      end
    end
  end

  def broadcast_appended(message)
    in_send_order do
      turns = Chat::ToolActivity::Turns.new(self)
      broadcast_withholding :append, target: "messages", askers: (turns.withholds?(message) ? [ creator ] : []),
        partial: message.to_partial_path, message: message
      broadcast_to_guests :append, target: "messages", partial: "messages/guest", message: message
    end
  end

  def broadcast_removed(message)
    broadcast_remove_to [ self, :messages ], target: message
    broadcast_remove_to [ self, :messages, :guests ], target: message if shown_to_guests?
  end

  def broadcast_queue
    in_send_order do
      senders = [ creator, *queued_messages.includes(:sender).map(&:sender) ].grep(User).uniq
      senders.each do |sender|
        Turbo::StreamsChannel.broadcast_stream_to [ self, :messages, sender ], content: queue_stream_for(sender)
      end
    end
  end

  def broadcast_turn
    in_send_order do
      broadcast_answers_of_turn
      broadcast_run
    end
  end

  def broadcast_deciders
    in_send_order do
      broadcast_status
      broadcast_answers_of_turn also_to: [ creator ]
    end
  end

  private
    def render_partial(partial, **locals)
      ApplicationController.renderer.new(script_name: account.slug).render(partial: partial, locals: locals)
    end

    def in_send_order
      outermost = @sent_at.nil?
      @sent_at ||= SendOrder.now
      yield
    ensure
      @sent_at = nil if outermost
    end

    def in_order(method: nil, data: {})
      { method: method, data: { **data, sent_at: @sent_at } }.compact
    end

    def broadcast_answers_of_turn(also_to: [])
      @streaming_turns = nil
      turn_start = messages.questions.maximum(:id) || 0
      turns = Chat::ToolActivity::Turns.new(self)

      messages.answers.where(id: turn_start..).includes(:feedbacks, ruby_llm_tool_calls: :result).with_attached_attachments.each do |message|
        askers = (turns.withholds?(message) ? [ creator ] : []) | also_to | deciders_reading(message.ruby_llm_tool_calls)
        broadcast_withholding :replace, target: message, method: :morph,
          askers: askers, partial: message.to_partial_path, message: message
        broadcast_to_guests :replace, target: message, method: :morph, partial: "messages/guest", message: message
      end
    end

    def each_run_follower
      if run? && agent
        timeline = Chat::Timeline.of(self)
        deciding = deciders.to_a
        agent.run_followers.group_by { deciding.include?(it) }.each_value do |followers|
          card = render_partial("agents/run", run: self, timeline: timeline, viewer: followers.first)
          followers.each { yield it, card }
        end
      end
    end

    def broadcast_agent_titles_to(follower)
      Turbo::StreamsChannel.broadcast_stream_to [ agent, :runs, follower ], content: agent.titles_stream(viewer: follower, sent_at: @sent_at)
    end

    def broadcast_chunk(chunk)
      message = chunk.message
      after = @last_chunk.last if @last_chunk&.first == message
      @last_chunk = [ message, chunk.index ]

      broadcast_append_to (streaming_turns.withholds_links?(message) ? [ self, :messages, creator ] : [ self, :messages ]),
        target: "#{ActionView::RecordIdentifier.dom_id(message)}_stream",
        html: ApplicationController.helpers.tag.span(chunk.content, data: { seq: chunk.index, after: after })
    end

    def broadcast_disclosed_text(message, text)
      in_send_order do
        turns = streaming_turns
        target = [ message, :content ]

        if shown_to_guests?
          broadcast_update_to [ self, :messages, :guests ], target: target, attributes: in_order(method: :morph),
            html: ApplicationController.helpers.streaming_markdown(text, disclosure: Message::Disclosure.nothing)
        end

        if turns.withholds_links?(message)
          broadcast_update_to [ self, :messages ], target: target, attributes: in_order(method: :morph, data: { withheld_from: creator_id.to_s }),
            html: ApplicationController.helpers.streaming_markdown(text, disclosure: turns.disclosure(message))
        end
      end
    end

    def streaming_turns
      @streaming_turns ||= Chat::ToolActivity::Turns.new(self)
    end

    def broadcast_messages
      in_send_order do
        askers = (Chat::ToolActivity::Turns.new(self).withholds_any? ? [ creator ] : []) | deciders_reading(undecided_tool_calls)
        broadcast_withholding :replace, target: "messages", method: :morph, askers: askers, partial: "chats/messages", chat: self
        broadcast_to_guests :replace, target: "messages", method: :morph, partial: "chats/messages", chat: self
      end
    end

    def broadcast_to_guests(action, target:, partial:, method: nil, **locals)
      if shown_to_guests?
        broadcast_action_to [ self, :messages, :guests ], action: action, target: target, attributes: in_order(method: method),
          html: render_partial(partial, viewer: guest_viewer, **locals)
      end
    end

    def broadcast_withholding(action, target:, askers:, partial:, method: nil, **locals)
      withheld_from = { withheld_from: askers.map(&:id).join(" ") } if askers.any?
      broadcast_action_to [ self, :messages ], action: action, target: target, attributes: in_order(method: method, data: withheld_from.to_h),
        html: render_partial(partial, **locals)

      askers.each do |asker|
        broadcast_action_to [ self, :messages, asker ], action: action, target: target, attributes: in_order(method: method),
          html: render_partial(partial, viewer: asker, **locals)
      end
    end

    def broadcast_status
      in_send_order do
        if chat = self.class.find_by(id: id)
          deciders = chat.deciders_reading(chat.undecided_tool_calls)
          broadcast_withholding :replace, target: [ self, :status ], askers: deciders,
            partial: "chats/status", chat: chat
          broadcast_withholding :update, target: [ self, :announcement ], askers: deciders,
            partial: "chats/announcement", chat: chat
          if chat.shown_to_guests?
            broadcast_replace_to [ self, :messages, :guests ], target: [ self, :status ], attributes: in_order,
              html: render_partial("chats/guest_status", chat: chat)
            broadcast_update_to [ self, :messages, :guests ], target: [ self, :announcement ], attributes: in_order,
              html: render_partial("chats/guest_announcement", chat: chat)
          end
          Decision.broadcast_for(chat) if chat.waiting_for_approval?
          chat.broadcast_run
        end
      end
    end
end
