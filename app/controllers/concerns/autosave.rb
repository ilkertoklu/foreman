module Autosave
  private
    def autosave(saved)
      if !request.format.turbo_stream?
        yield saved
      elsif lookup_context.exists?(action_name, _prefixes)
        render status: saved ? :ok : :unprocessable_content
      else
        head saved ? :no_content : :unprocessable_content
      end
    end
end
