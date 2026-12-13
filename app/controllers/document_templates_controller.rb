class DocumentTemplatesController < ApplicationController
  include BlobStreaming

  before_action :refuse_prefetch, :set_template

  def show
    stream_blob @template.file.blob
  end

  private
    def set_template
      @template = DocumentTemplate.visible_to(Current.user).find(params[:id])
    end
end
