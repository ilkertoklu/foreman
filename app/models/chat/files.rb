module Chat::Files
  extend ActiveSupport::Concern

  TOOLS = RubyLLM::FileStore::Tools.classes([ :read ]).map(&:tool_name).freeze
  RESULTS = "results"

  class_methods do
    def made_by(attachment)
      attachment.record.parent_tool_call&.id
    end
  end

  def made_files
    ActiveStorage::Attachment.where(record_type: Message.name, name: "attachments", record_id: messages.tool_results.where.not(id: file_readings).select(:id))
      .includes(:blob, record: :ruby_llm_parent_tool_call).order(:id).group_by { Chat.made_by(it) }
  end

  def document_templates
    DocumentTemplate.for(self)
  end

  def document_template_folders
    document_templates.to_h { [ it.folder_for_code, it.copy_for_code.to_s ] }
  end

  def file_readings
    tool_calls.where(name: TOOLS).select(:result_id)
  end

  def reveals_attachment?(attachment, to:)
    !attachment.record.tool_result? || Chat::ToolActivity::Turns.new(self, viewer: to).reveals_file?(attachment)
  end

  private
    def keep_files_code_made_since(question)
      tool_calls.where(name: RubyLLM::CodeExecution.tool_name, messages: { id: question.id.. }).includes(:result).each { keep_code_files(it) }
    end

    def keep_code_files(tool_call)
      return unless tool_call&.name == RubyLLM::CodeExecution.tool_name && (result = tool_call.result)

      blobs = ruby_llm_chat_files.where(path: Array(result.code_report["files"])).with_attached_file.index_by(&:path).values.map { it.file.blob }
        .reject { already_on_a_message?(it) }
      result.attachments.attach(blobs) if blobs.any?
    end

    def already_on_a_message?(blob)
      ActiveStorage::Attachment.exists?(blob: blob, record_type: Message.name)
    end
end
