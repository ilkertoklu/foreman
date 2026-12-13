require "test_helper"

class StyleguidesControllerTest < ActionDispatch::IntegrationTest
  test "show renders every component" do
    get styleguide_path

    assert_response :success
    %w[ .brand .btn .stamp .badge .mark .sheet__overline .input .checkbox .switch .alert .alert.errors .empty .bar .bar__place .decisions-count
        .jump-panel .usage-panel .shortcuts .crumbs__sheet .sheet__row .lists__item .dialog .menu .toast .composer .prose .chat-head .chats__row .chat-status__waiting
        .approval .approval--signed .approval--others .question .server-question .connect-request .agent-proposal .decision .decision-row
        .agent-face .agent-row .agent-facts .agent-status .run-card .recipe-card .settings__row .settings__footer .settings-pages .service .plan__row
        .projects__row .project-form__choice .instructions .welcome .home__project .auth__sheet .first-agent__row ].each do |selector|
      assert_select selector
    end
  end

  test "show draws its samples from records it doesn't keep" do
    assert_no_changes -> { [ Identity.count, Account.count, User.count, Chat.count, Message.count, Agent.count, Connection.count ] } do
      assert_no_enqueued_jobs do
        get styleguide_path
      end
    end

    assert_response :success
  end

  test "show opens at its top, with no sample taking the focus" do
    get styleguide_path

    assert_empty css_select("[autofocus]").reject { it.ancestors("dialog").any? }
  end

  test "show gives every element its own id" do
    get styleguide_path

    ids = css_select("[id]").map { it["id"] }
    assert_empty ids.tally.select { |_, count| count > 1 }.keys
  end

  test "show draws the reply box in the states the server draws" do
    get styleguide_path

    assert_select ".styleguide__state .composer", count: 5
    assert_select ".composer__error:not([hidden])", text: /report\.exe/
    assert_select ".chat-main:has(.chat-status--responding) .composer__stop"
    assert_select ".chat-main:has(.chat-status--waiting_for_approval) .composer__send"
    assert_select ".composer__web-on:not([hidden])", "Web"
    assert_select ".composer__mode[data-value=edits]"
  end

  test "show draws a decision card in each of its states" do
    get styleguide_path

    assert_select ".approval__state", text: "Waiting for your approval"
    assert_select ".approval--others .approval__state", text: "Waiting for David Clark to approve"
    assert_select ".approval__editor"
    assert_select ".question__deadline--overdue"
    assert_select ".server-question__url a"
    assert_select ".approval--signed .approval__state", text: "Denied"
    assert_select ".approval--signed .approval__state", text: "Rehearsal"
  end

  test "show draws every token in both schemes" do
    get styleguide_path

    assert_select ".styleguide__scheme--light .styleguide__swatch code", text: "--pending"
    assert_select ".styleguide__scheme--dark .styleguide__swatch code", text: "--highlight"
  end
end
