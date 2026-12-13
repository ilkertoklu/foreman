class DocumentTemplate < ApplicationRecord
  MAX_BYTES = 25.megabytes
  COPIES_FOR_CODE = Rails.root.join("tmp/document_templates")
  KINDS = { "word" => "Word", "excel" => "Excel", "powerpoint" => "PowerPoint" }.freeze
  TEMPLATE_FORMATS = %w[ .dotx .potx .xltx ]

  belongs_to :account, default: -> { owner.is_a?(Account) ? owner : owner.account }
  belongs_to :owner, polymorphic: true
  belongs_to :creator, class_name: "User", default: -> { Current.user }, optional: true

  has_one_attached :file

  enum :kind, KINDS.keys.index_by(&:itself)

  validate :clean_office_file

  scope :ordered, -> { in_order_of(:kind, KINDS.keys) }
  scope :listed, -> { includes(:creator).with_attached_file }

  attr_reader :office_file

  delegate :template_owner_name, to: :owner

  def self.for(chat)
    owners = [ chat.working_project, chat.creator, chat.account ].compact
    where(owner: owners).includes(:owner, file_attachment: :blob).ordered.group_by(&:kind).values
      .map { |templates| templates.min_by { |template| owners.index { it.class.polymorphic_name == template.owner_type && it.id == template.owner_id } } }
  end

  def self.upload(owner, uploaded_file)
    new(owner: owner, upload: uploaded_file).tap do |template|
      transaction do
        if template.valid?
          where(owner: owner, kind: template.kind).destroy_all
          template.save!
        end
      end
    end
  end

  def self.visible_to(user)
    where(owner: user.account).or(where(owner: user)).or(where(owner_type: Project.polymorphic_name, owner_id: user.visible_projects.select(:id)))
  end

  def upload=(uploaded_file)
    return unless uploaded_file.respond_to?(:read)

    @office_file = OfficeFile.new(uploaded_file.read, filename: uploaded_file.original_filename)
    uploaded_file.rewind
    self.kind = office_file.kind
    file.attach(io: uploaded_file, filename: office_file.filename, content_type: content_type) if office_file.error.nil?
  end

  def name
    file.filename.to_s
  end

  def in_template_format?
    name.end_with?(*TEMPLATE_FORMATS)
  end

  def kind_name
    KINDS.fetch(kind)
  end

  def folder_for_code
    "templates/#{kind}"
  end

  def path_for_code
    "#{folder_for_code}/#{name}"
  end

  def copy_for_code
    COPIES_FOR_CODE.join(file.key).tap do |folder|
      unless folder.join(name).exist?
        partial = COPIES_FOR_CODE.join("#{file.key}.#{SecureRandom.hex(4)}.partial")
        FileUtils.mkdir_p(folder)
        File.binwrite(partial, file.download)
        File.rename(partial, folder.join(name))
      end
    end
  end

  def content_type
    { "word" => FileText::WORD, "excel" => FileText::EXCEL, "powerpoint" => FileText::POWERPOINT }.fetch(kind)
  end

  private
    def clean_office_file
      if office_file
        errors.add :base, office_file.error if office_file.error
      elsif !file.attached?
        errors.add :base, "Choose a file."
      end
    end
end
