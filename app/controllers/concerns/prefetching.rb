module Prefetching
  private
    def prefetch?
      request.headers["Sec-Purpose"].to_s.start_with?("prefetch") || request.headers["X-Sec-Purpose"] == "prefetch"
    end

    def refuse_prefetch
      refuse_prefetch_as :too_early if prefetch?
    end

    def refuse_prefetch_as(status)
      head status, content_type: "text/plain"
    end
end
