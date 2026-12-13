module Chat::SideChats
  extend ActiveSupport::Concern

  included do
    belongs_to :main_chat, class_name: "Chat", optional: true, inverse_of: :side_chats
    has_many :side_chats, class_name: "Chat", foreign_key: :main_chat_id, inverse_of: :main_chat, dependent: :destroy

    scope :main_chats, -> { where(main_chat_id: nil) }
  end

  def side_chat?
    main_chat_id?
  end

  def start_side_chat(content, **options)
    side_chats.where(creator: creator).start(content, **options)
  end
end
