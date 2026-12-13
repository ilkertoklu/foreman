class Integration::Microsoft::ReadMailAttachment < Integration::Microsoft::Tool
  include Files

  def self.title = "Read email attachment"

  description "Reads an email attachment: Word, Excel, PowerPoint, PDF and text files. read_mail lists the attachments."
  parameter :id, description: "The email's id"
  parameter :attachment_id, description: "Attachment id from read_mail"

  def read_only? = true

  def execute(id:, attachment_id:)
    path = "me/messages/#{escape(id)}/attachments/#{escape(attachment_id)}"
    file = graph.get(path, "$select" => "name,size")
    ensure_readable file

    bytes = graph.get(path)["contentBytes"] or refuse "#{file["name"]} isn't a file; it's an attached email or a link"
    file_contents file["name"], file["name"], Base64.decode64(bytes)
  end
end
