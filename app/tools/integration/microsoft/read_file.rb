class Integration::Microsoft::ReadFile < Integration::Microsoft::Tool
  include Files

  def self.title = "Read file"

  description "Reads the contents of a OneDrive or SharePoint file: Word, Excel, PowerPoint, PDF and text files."
  parameter :drive_id, description: "Drive id from search_files"
  parameter :item_id, description: "File id from search_files"

  def read_only? = true

  def execute(drive_id:, item_id:)
    file = graph.get("drives/#{escape(drive_id)}/items/#{escape(item_id)}")
    refuse "#{file["name"]} is a folder; choose a file inside it" unless file["file"]
    ensure_readable file

    url = file["@microsoft.graph.downloadUrl"] or refuse "#{file["name"]} can't be downloaded; you may only have permission to view it"
    file_contents "#{file["name"]} — #{file["webUrl"]}", file["name"], graph.download_from_signed_address(url, limit: MAX_FILE_BYTES)
  end
end
