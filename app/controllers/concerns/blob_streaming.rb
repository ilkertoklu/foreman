module BlobStreaming
  extend ActiveSupport::Concern
  include ActiveStorage::Streaming

  INLINE_TYPES = Upload::TYPES.keys.select { it.start_with?("image/") } + %w[ application/pdf ]

  private
    def stream_blob(blob)
      response.headers["X-Content-Type-Options"] = "nosniff"
      send_blob_stream blob, disposition: INLINE_TYPES.include?(blob.content_type) ? :inline : :attachment
    end
end
