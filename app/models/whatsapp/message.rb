class Whatsapp::Message
  MEDIA_TYPES = %w[ image document audio video sticker ]

  def self.all_in(payload)
    Array(payload["entry"]).flat_map { Array(it["changes"]) }.select { it["field"] == "messages" }
      .flat_map { Array(it.dig("value", "messages")) }
  end

  def initialize(data)
    @data = data
  end

  def receive
    return unless first_delivery?

    if (code = link_code) && (phone = Phone.link(code, from))
      phone.say "Your number is linked to your #{phone.user.account.name} account on Foreman. Write your questions here, and send “#{Phone::NEW_CHAT_COMMAND}” to start a new chat."
    elsif (phone = Phone.linked.find_by(number: from))
      receive_from phone
    else
      Rails.logger.info "WhatsApp message #{id} from an unlinked number ending #{from.to_s.last(4)} left unanswered"
    end
  end

  private
    def first_delivery?
      Rails.cache.write("whatsapp/messages/#{id}", true, unless_exist: true, expires_in: 1.day)
    end

    def id
      @data["id"]
    end

    def from
      @data["from"]
    end

    def type
      @data["type"]
    end

    def text
      @data.dig("text", "body") || @data.dig(type, "caption") || ""
    end

    def link_code
      text.scan(/[1-9A-HJ-NP-Za-km-z]{10}/).find { Phone.exists?(link_code: it) }
    end

    def receive_from(phone)
      phone.touch :last_message_at
      show_typing

      if type.in?(MEDIA_TYPES + %w[ text ])
        files, error = attachments
        error ? phone.say(error) : phone.ask(text, files: files)
      else
        phone.say "I can’t read this kind of message. Send your question as text, with a file attached if you need one."
      end
    end

    def attachments
      files = Array(attachment)

      if (error = Upload.new(files).error)
        files.each(&:purge)
        [ [], error ]
      else
        [ files, nil ]
      end
    rescue Whatsapp::Error => error
      [ [], "I couldn’t get the file: #{error.message}. Try sending it again." ]
    end

    def show_typing
      Whatsapp.mark_read id
    rescue Whatsapp::Error
    end

    def attachment
      if type.in?(MEDIA_TYPES)
        content, content_type = Whatsapp.download(@data.dig(type, "id"), limit: Upload::MAX_BYTES)
        ActiveStorage::Blob.create_and_upload!(io: StringIO.new(content), filename: filename(content_type))
      end
    end

    def filename(content_type)
      @data.dig("document", "filename").presence || "whatsapp-#{type}#{Upload::TYPES[content_type] || Rack::Mime::MIME_TYPES.invert[content_type]}"
    end
end
