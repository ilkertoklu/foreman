module Integration::Microsoft::Tool::Files
  MAX_FILE_BYTES = 10.megabytes

  private
    def ensure_readable(file)
      refuse "#{file["name"]} can't be read; only Word, Excel, PowerPoint, PDF and text files can" unless Integration::Microsoft::FileText.readable?(file["name"])
      refuse "#{file["name"]} is too large to read (10 MB at most)" if file["size"].to_i > MAX_FILE_BYTES
    end

    def file_contents(heading, name, bytes)
      content = Integration::Microsoft::FileText.new(name, bytes).content
      content.is_a?(String) ? "#{heading}\n\n#{content}" : [ heading, content ]
    end
end
