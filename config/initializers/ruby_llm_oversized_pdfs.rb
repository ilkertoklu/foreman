module OversizedPdfs
  DENSEST_PAGE_TOKENS = 3_000

  private
    def supported_message_attachment?(message, attachment)
      super && !oversized_pdf?(message, attachment)
    end

    def oversized_pdf?(message, attachment)
      return false unless message.role == :user && attachment.pdf? && @model&.context_window

      room = (@model.context_window * @config.context_budget.to_h.fetch(:per_request, 1) / DENSEST_PAGE_TOKENS).floor
      message.attachments.select(&:pdf?).each do |pdf|
        pages = pages_or_none_when_unreadable(pdf)
        return pages > room if pdf.equal?(attachment)
        room -= pages if pages <= room
      end
      false
    end

    def pages_or_none_when_unreadable(pdf)
      FileText::Pdf.new(pdf.content.to_s.b).pages
    rescue FileText::Unreadable
      0
    end
end

RubyLLM::Protocol.prepend OversizedPdfs
