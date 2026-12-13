class AgentMailer < ApplicationMailer
  ATTACHMENT_LIMIT = 10.megabytes

  helper MarkdownHelper, ApprovalsHelper

  def approval_needed(run, decider = run.creator)
    return unless run.agent

    @run, @decider = run, decider
    @question = Chat::Question.waiting_in(run)
    @url = if @question || !run.accessible_to?(decider)
      decisions_url(selected: @question&.tool_call&.id, script_name: run.account.slug)
    else
      chat_url(run, script_name: run.account.slug)
    end

    mail to: decider.email_address, subject: @question ? "#{run.agent.name} has a question for you" : "#{run.agent.name} is waiting for your approval"
  end

  def run_finished(run)
    return unless run.agent

    @run = run
    @url = chat_url(run, script_name: run.account.slug)
    @files = run.made_files.values.flatten
    attach @files

    mail to: run.agent.delivery_addresses, subject: "#{run.agent.name}: #{I18n.l(run.created_at, format: :short)}"
  end

  def run_failed(run)
    return unless run.agent

    @run = run
    @url = chat_url(run, script_name: run.account.slug)

    mail to: run.agent.delivery_addresses, subject: "#{run.agent.name} couldn’t finish its run"
  end

  private
    def attach(files)
      if files.any? && files.sum(&:byte_size) <= ATTACHMENT_LIMIT
        files.each { attachments[it.filename.to_s] = { mime_type: it.content_type, content: it.download } }
      end
    end
end
