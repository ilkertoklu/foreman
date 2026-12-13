class Integration::Microsoft::SearchFiles < Integration::Microsoft::Tool
  def self.title = "Search files"

  description "Searches OneDrive and SharePoint files."
  parameter :query, description: "Words from the file name or its contents"

  def read_only? = true

  def execute(query:)
    refuse "Write the words to search for" if query.blank?

    hits = graph.post("search/query", requests: [ { entityTypes: %w[ driveItem ], query: { queryString: query }, from: 0, size: RESULTS } ])
      .fetch("value").flat_map { it["hitsContainers"].to_a }.flat_map { it["hits"].to_a }

    return %(No files found for "#{query}".) if hits.empty?

    lines = hits.map.with_index(1) do |hit, number|
      file = hit["resource"]
      modified = [ time(file["lastModifiedDateTime"]), file.dig("lastModifiedBy", "user", "displayName") ].compact.join(", ")
      "#{number}. #{file["name"]} — #{file["webUrl"]}\n   drive: #{file.dig("parentReference", "driveId")} · file: #{file["id"]} · modified: #{modified}" \
        "#{"\n   #{strip_tags(hit["summary"])}" if hit["summary"].present?}"
    end
    %(#{quantity(hits.size, "file")} for "#{query}":\n#{lines.join("\n")})
  end
end
