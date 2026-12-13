# Colours that leave the stylesheets (the browser's bar, e-mail) are read from the stylesheet's own tokens and
# its places' backgrounds, so the palette is changed in one place.
class Palette
  STYLESHEET = Rails.root.join("app/assets/stylesheets/_global.css")
  SCHEMES = %w[ light dark ].freeze

  class << self
    def [](token, scheme)
      resolve tokens.fetch(token), scheme
    end

    def background(place, scheme)
      self[places.fetch(place, "background"), scheme]
    end

    def solid(token, scheme, on:)
      *color, alpha = channels(self[token, scheme])
      ground = channels(self[on, scheme])
      "#%02x%02x%02x" % color.zip(ground).map { |top, bottom| (bottom + (top - bottom) * alpha / 255.0).round }
    end

    private
      def tokens
        @tokens ||= STYLESHEET.read.scan(/^\s+--([\w-]+): (.+);$/).to_h
      end

      def places
        @places ||= STYLESHEET.read.scan(/\.place--([\w-]+)\) \{ --background: var\(--([\w-]+)\); \}/).to_h
      end

      def resolve(value, scheme)
        case value
        when /\Alight-dark\((.+), (.+)\)\z/ then resolve(scheme == "dark" ? $2 : $1, scheme)
        when /\Avar\(--([\w-]+)\)\z/ then self[$1, scheme]
        else value
        end
      end

      def channels(hex)
        digits = hex.delete_prefix("#")
        digits = digits.chars.map { it * 2 }.join if digits.size <= 4
        values = digits.scan(/../).map(&:hex)
        values.size == 3 ? [ *values, 255 ] : values
      end
  end
end
