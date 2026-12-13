module ConnectionsHelper
  BRANDS = %i[ microsoft_365 outlook teams onedrive sharepoint microsoft google gmail google_drive google_calendar
                github gitlab atlassian hubspot whatsapp ].freeze

  BRANDS_WITH_A_LOGO_FOR_DARK_GROUNDS = %i[ github atlassian ].freeze

  BRAND_OF_INTEGRATION = { "microsoft" => :microsoft_365 }.freeze
  BRAND_OF_SERVICE = { "Outlook" => :outlook, "Teams" => :teams, "OneDrive" => :onedrive, "SharePoint" => :sharepoint }.freeze

  def integration_brand(integration, service: nil)
    BRAND_OF_SERVICE.fetch(service) { BRAND_OF_INTEGRATION.fetch(integration.key) { integration.key.to_sym } }
  end

  def integration_logo(integration, service: nil)
    brand = integration_brand(integration, service:)

    if BRANDS.include?(brand)
      brand_logo brand
    else
      framed_icon :plug
    end
  end

  def brand_logo_or_icon(mark)
    BRANDS.include?(mark) ? brand_logo(mark) : icon(mark)
  end

  def brand_logo_or_framed_icon(mark, **options)
    BRANDS.include?(mark) ? brand_logo(mark) : framed_icon(mark, **options)
  end

  def framed_icon(name, **options)
    tag.span icon(name), class: "integration-logo", **options
  end

  def brand_logo(brand)
    tag.span class: "integration-logo" do
      tag.picture do
        safe_join [ (brand_logo_for_dark_grounds(brand) if BRANDS_WITH_A_LOGO_FOR_DARK_GROUNDS.include?(brand.to_sym)),
                    image_tag(brand_logo_path(brand), alt: "", width: 16, height: 16, decoding: "async") ]
      end
    end
  end

  def brand_logo_path(brand, ground: nil)
    image_path "integrations/#{[ brand.to_s.dasherize, ground ].compact.join("-on-")}.svg"
  end

  private
    def brand_logo_for_dark_grounds(brand)
      tag.source srcset: brand_logo_path(brand, ground: :dark), media: dark_ground_media
    end
end
