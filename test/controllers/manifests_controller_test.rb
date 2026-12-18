require "test_helper"

class ManifestsControllerTest < ActionDispatch::IntegrationTest
  test "inside an account the manifest offers the four places and takes shared text into a new chat" do
    slug = accounts(:acme).slug
    get "#{slug}/manifest.json"

    manifest = response.parsed_body
    assert_equal "#{slug}/", manifest["start_url"]
    assert_equal [ "New chat", "Decisions", "Chats", "Settings" ], manifest["shortcuts"].pluck("name")
    assert_equal [ "#{slug}/chats/new", "#{slug}/decisions", "#{slug}/chats", "#{slug}/profile" ], manifest["shortcuts"].pluck("url")
    assert_equal({ "action" => "#{slug}/chats/new", "method" => "GET", "params" => { "text" => "content", "url" => "url" } }, manifest["share_target"])
  end

  test "a guest's manifest opens on the chats shown to them, with nothing they couldn't open" do
    slug = accounts(:acme).slug
    guest = users(:customer_acme)
    within_account accounts(:acme)
    sign_in_as guest.identity

    get "#{slug}/manifest.json"

    manifest = response.parsed_body
    assert_equal "#{slug}/chats", manifest["start_url"]
    assert_equal [ [ "Chats", "#{slug}/chats" ] ], manifest["shortcuts"].pluck("name", "url")
    assert_nil manifest["share_target"]
  end

  test "a member signed in gets every place" do
    slug = accounts(:acme).slug
    within_account accounts(:acme)
    sign_in_as identities(:mike)

    get "#{slug}/manifest.json"

    assert_equal [ "New chat", "Decisions", "Chats", "Settings" ], response.parsed_body["shortcuts"].pluck("name")
  end

  test "outside any account the manifest has no shortcuts" do
    get "/manifest.json"

    assert_equal "/", response.parsed_body["start_url"]
    assert_nil response.parsed_body["shortcuts"]
  end

  test "the service worker is served from the root, so it covers every account" do
    get "/service-worker.js"

    assert_response :success
    assert_includes response.body, "/preview.json"
  end

  test "account pages link their own manifest" do
    within_account accounts(:acme)
    sign_in_as identities(:amy)

    get chats_path

    assert_select "link[rel=manifest][href=?]", "#{accounts(:acme).slug}/manifest.json"
  end

  test "the app offers an installable manifest, linked from every page" do
    get pwa_manifest_path(format: :json)

    assert_response :success
    assert_equal "Foreman", response.parsed_body["name"]
    assert_equal "standalone", response.parsed_body["display"]

    get landing_path
    assert_select "link[rel=manifest][href=?]", "/manifest.json"
  end

  test "the icons the manifest and the page name are there, at the sizes they claim" do
    get pwa_manifest_path(format: :json)
    icons = response.parsed_body["icons"]
    assert_equal [ %w[ /icon-192.png any ], %w[ /icon.png any ], %w[ /icon-maskable.png maskable ] ], icons.map { it.values_at("src", "purpose") }

    get landing_path
    linked = css_select("link[rel=icon], link[rel=apple-touch-icon]").map { { "src" => it["href"], "sizes" => it["sizes"] } }
    assert_includes linked.pluck("src"), "/apple-touch-icon.png"

    (icons + linked).each do |icon|
      file = Rails.public_path.join(icon["src"].delete_prefix("/"))
      assert file.exist?, icon["src"]
      assert_equal icon["sizes"], png_size(file), icon["src"] if icon["sizes"]&.match?(/\A\d+x\d+\z/)
    end
    assert_equal "180x180", png_size(Rails.public_path.join("apple-touch-icon.png"))
  end

  private
    def png_size(file)
      file.binread(24).unpack("@16NN").join("x")
    end
end
