class ImageFile::Transformer < ActiveStorage::Transformers::Transformer
  private
    def process(file, format:)
      saver = transformations.fetch(:saver, {})
      unless transformations.key?(:resize_to_limit) && transformations.except(:resize_to_limit, :saver).empty? && saver.except(:quality, :strip).empty?
        raise ArgumentError, "ImageFile makes only a copy within a size, not #{transformations.inspect}"
      end

      width, height = transformations[:resize_to_limit]
      copy = ImageFile.new(file).copy(width: width, height: height, format: format, quality: saver[:quality])
      Tempfile.new([ "copy", ".#{format}" ], binmode: true).tap { it.write(copy); it.rewind }
    end
end
