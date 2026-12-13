module PagesHelper
  TRAIL_PITCH = 96
  TRAIL_STOP_RADIUS = 22
  TRAIL_MARK_SIZE = 24

  def home_sections
    sections = { "decisions" => "Decisions", "plain-words" => "Plain words", "recipes" => "Recipes", "connections" => "Connections", "everywhere" => "Everywhere", "permissions" => "Permissions", "pricing" => "Pricing", "faq" => "Frequently asked questions" }
    Foreman.billing? ? sections : sections.except("pricing")
  end

  def start_label
    if authenticated? then "Go to the app"
    elsif Foreman.billing? then "Try it free"
    else "Get started"
    end
  end

  def offers_trial?
    Foreman.billing? && (!authenticated? || Current.identity.trial_available?)
  end

  def start_path(membership)
    authenticated? ? way_back_to_the_app(membership) : new_session_path
  end

  def way_back_to_the_app(membership)
    membership ? root_path(script_name: membership.account.slug) : session_menu_path
  end

  def way_into_the_app(membership)
    if membership.nil?
      session_menu_path
    elsif membership.guest?
      root_path(script_name: membership.account.slug)
    else
      decisions_path(script_name: membership.account.slug)
    end
  end

  def ready_apps
    Integration.ready.flat_map { |integration| integration.services.map { [ integration, it ] } }
  end

  def visitor_greeting(membership)
    person = membership || Current.identity.memberships.first
    tag.span person.first_name, class: "home-nav__person" if person
  end

  def way_into_the_app_label(membership)
    membership&.guest? ? "Chats" : "Decisions"
  end

  def trail_tag(integrations)
    stops = integrations.size.succ.times.map { [ TRAIL_PITCH / 2 + it * TRAIL_PITCH, it.even? ? 34 : 62 ] }
    width = stops.size * TRAIL_PITCH

    tag.svg class: "home-trail", viewBox: "0 0 #{width} #{TRAIL_PITCH}", width:, height: TRAIL_PITCH, aria: { hidden: true } do
      safe_join [
        tag.path(class: "home-trail__line", d: trail_line(stops)),
        integrations.zip(stops).map { |integration, (x, y)| trail_stop(x, y) + trail_logo(integration, x, y) },
        trail_stop(*stops.last, last: true),
        trail_mark(:signpost, *stops.last, class: "home-trail__sign")
      ]
    end
  end

  private
    def trail_line(stops)
      stops.each_cons(2).reduce("M#{stops.first.join(" ")}") do |line, ((from_x, from_y), (to_x, to_y))|
        "#{line}C#{from_x + TRAIL_PITCH / 2} #{from_y} #{to_x - TRAIL_PITCH / 2} #{to_y} #{to_x} #{to_y}"
      end
    end

    def trail_stop(x, y, last: false)
      tag.circle class: class_names("home-trail__stop", "home-trail__stop--last": last), cx: x, cy: y, r: TRAIL_STOP_RADIUS
    end

    def trail_logo(integration, x, y)
      brand = integration_brand(integration)

      if ConnectionsHelper::BRANDS.include?(brand)
        tag.image href: brand_logo_path(brand), x: x - TRAIL_MARK_SIZE / 2, y: y - TRAIL_MARK_SIZE / 2, width: TRAIL_MARK_SIZE, height: TRAIL_MARK_SIZE
      else
        trail_mark :plug, x, y, class: "home-trail__plug"
      end
    end

    def trail_mark(name, x, y, **options)
      tag.g icon_paths(name), transform: "translate(#{x - TRAIL_MARK_SIZE / 2} #{y - TRAIL_MARK_SIZE / 2})", **options
    end
end
