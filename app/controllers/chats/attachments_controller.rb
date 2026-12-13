class Chats::AttachmentsController < ApplicationController
  include ChatScoped, BlobStreaming

  allow_readers
  before_action :refuse_prefetch

  def show
    attachment = @chat.message_attachments.find(params[:id])
    raise ActiveRecord::RecordNotFound unless @chat.reveals_attachment?(attachment, to: Current.user)

    stream_blob attachment.blob
  end
end
