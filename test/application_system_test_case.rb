require "test_helper"
require "capybara/cuprite"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  BROWSER_PATH = ENV.fetch("BROWSER_PATH") do
    Dir[File.expand_path("~/{Library/Caches,.cache}/ms-playwright/chromium_headless_shell-*/chrome-headless-shell-*/chrome-headless-shell")]
      .max_by { it[/chromium_headless_shell-(\d+)/, 1].to_i } or
      raise "System tests need a browser: install Playwright's Chromium (npx playwright install chromium) or set BROWSER_PATH."
  end

  REPLY_BOX = "textarea[data-composer-target=input]"

  WITHOUT_A_MOUSE_LIKE_CI = { "blink-settings" => "primaryPointerType=1,availablePointerTypes=1,primaryHoverType=1,availableHoverTypes=1" }

  EVERY_CONTROLLER_CONNECTED = <<~JS
    [ ...document.querySelectorAll("[data-controller]") ].every((element) =>
      element.dataset.controller.split(/\\s+/).filter(Boolean).every((identifier) =>
        window.Stimulus?.getControllerForElementAndIdentifier(element, identifier)))
  JS

  # Cuprite takes an element whose center shows one of its own children, like a button's label, for a covered one and
  # scrolls the page to center it. A menu anchored to its button follows that scroll only at the next frame, so a click
  # aimed before that frame lands beside the item.
  CLICKS_LEAVE_ELEMENTS_IN_VIEW_WHERE_THEY_ARE = <<~JS
    Object.defineProperty(window, "_cuprite", { configurable: true, set(cuprite) {
      Object.defineProperty(window, "_cuprite", { value: cuprite, writable: true, configurable: true })
      cuprite._isInViewport = (node) => {
        const { top, left, bottom, right, width, height } = node.getBoundingClientRect()
        return top >= 0 && left >= 0 && bottom <= innerHeight && right <= innerWidth &&
          node.contains(document.elementFromPoint(left + width / 2, top + height / 2))
      }
    } })
  JS

  PATIENCE_WHILE_SEVERAL_SUITES_SHARE_THE_MACHINE = 20

  Capybara.default_max_wait_time = PATIENCE_WHILE_SEVERAL_SUITES_SHARE_THE_MACHINE
  driven_by :cuprite, screen_size: [ 1440, 900 ], options: { browser_path: BROWSER_PATH, browser_options: WITHOUT_A_MOUSE_LIKE_CI,
    init_scripts: [ { source: CLICKS_LEAVE_ELEMENTS_IN_VIEW_WHERE_THEY_ARE } ],
    timeout: PATIENCE_WHILE_SEVERAL_SUITES_SHARE_THE_MACHINE, process_timeout: PATIENCE_WHILE_SEVERAL_SUITES_SHARE_THE_MACHINE }

  include SessionTestHelper

  def visit(...)
    super.tap { wait_until_every_controller_connects }
  end

  private
    def sign_in_as(identity)
      visit new_session_path
      page.driver.browser.cookies.set name: "session_token", value: Rack::Utils.escape(session_cookie_for(identity)), url: current_url
    end

    def assert_eventually(message = "It never came true")
      assert page.document.synchronize { yield or raise Capybara::ExpectationNotMet, message }
    rescue Capybara::ExpectationNotMet
      flunk message
    end

    def stop_listening_to_broadcasts
      page.execute_script("document.querySelectorAll('turbo-cable-stream-source').forEach(source => source.remove())")
      assert_no_selector "turbo-cable-stream-source", visible: :all
      assert_no_selector "turbo-stream", visible: :all
    end

    def deliver(*streams)
      page.execute_script("arguments[0].forEach((stream) => Turbo.renderStreamMessage(stream))", streams.flatten.map(&:to_s))
      assert_no_selector "turbo-stream", visible: :all
    end

    def use_browser_text_size(pixels)
      page.driver.browser.page.command("Page.setFontSizes", fontSizes: { standard: pixels, fixed: pixels * 13 / 16 })
    end

    def assert_no_horizontal_scroll
      assert_eventually("The page scrolls sideways") do
        page_width, window_width = page.evaluate_script("[ document.documentElement.scrollWidth, document.documentElement.clientWidth ]")
        page_width <= window_width
      end
    end

    def accessible_name(element)
      page.driver.browser.page.command("Accessibility.getPartialAXTree", backendNodeId: element.native.node.backend_node_id, fetchRelatives: false)
        .dig("nodes", 0, "name", "value")
    end

    def open_jump_panel
      find(".bar__jump").click unless has_selector?("#jump_panel:popover-open", wait: 0)
      assert_selector "#jump_panel:popover-open"
    end

    def open_jump_panel_menu_of(name)
      open_jump_panel
      row = find("#jump_panel .jump-panel__row", text: name, match: :first)
      row.find("a.jump-panel__item").execute_script("this.focus()")
      within(row) { click_on "Edit" }
    end

    def move_the_cursor_away_while_a_broadcast_lands
      page.execute_script <<~JS, Turbo::StreamsChannel.turbo_stream_action_tag(:append, target: "main", template: "")
        Turbo.renderStreamMessage(arguments[0])
        document.activeElement.blur()
      JS
      page.evaluate_async_script "requestAnimationFrame(() => requestAnimationFrame(arguments[0]))"
    end

    def wait_until_every_controller_connects
      page.document.synchronize do
        raise Capybara::ExpectationNotMet, "Not every Stimulus controller on #{current_url} connected" unless page.evaluate_script(EVERY_CONTROLLER_CONNECTED)
      end
    end
end
