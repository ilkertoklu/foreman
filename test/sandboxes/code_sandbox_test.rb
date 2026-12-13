require "test_helper"

class QuickSandbox < CodeSandbox
  timeout 3
end

class BrokenSandbox
  Result = Data.define(:stdout, :stderr, :exit_code) { def timed_out? = false }

  def supported? = true

  def run(*command, **)
    raise MXC::Error, "Seatbelt: process timed out, but teardown failed" if command.last.to_s.end_with?("main.py")

    Result.new(stdout: "", stderr: "", exit_code: 0)
  end
end

class FrugalSandbox < CodeSandbox
  limits cpu_time: 1, **({ memory: 256.megabytes } if RUBY_PLATFORM.include?("linux"))
end

class CodeSandboxTest < ActiveSupport::TestCase
  setup do
    @user = users(:amy_acme)
    @chat = @user.chats.start("Look into the files", model: ChatModel.default_for(@user))
    @chat.messages.first.attachments.attach(io: StringIO.new("month,sales\nJanuary,120"), filename: "sales.csv", content_type: "text/csv")
  end

  test "code sees its own chat's files, not another chat's, neither in attachments nor on disk" do
    other = users(:mike_acme).chats.start("Salaries", model: ChatModel.default_for(users(:mike_acme)))
    other.messages.first.attachments.attach(io: StringIO.new("name,salary\nDavid,90000"), filename: "salaries.csv", content_type: "text/csv")
    stored = ActiveStorage::Blob.service.path_for(other.messages.first.attachments.sole.key)
    assert File.exist?(stored)

    report = run_in(@chat, <<~PY)
      import os
      print(sorted(os.listdir("attachments")))
      #{attempt("open(#{stored.to_json}).read()")}
      #{attempt("os.listdir(#{File.dirname(stored).to_json})")}
    PY

    assert_equal "['sales.csv']", report["stdout"].lines.first.chomp
    assert_no_match "salary", report["stdout"]
    assert_no_match "reached", report["stdout"]
  end

  test "code reads nothing of the application, its secrets or its database" do
    secret = Rails.root.join("tmp/sandbox-secret-#{SecureRandom.hex(4)}").tap { File.write(it, "secret") }

    report = run_in(@chat, <<~PY)
      #{attempt("open(#{secret.to_s.to_json}).read()")}
      #{attempt("open(#{Rails.root.join("Gemfile").to_s.to_json}).read()")}
      #{attempt("open(#{ActiveRecord::Base.connection_db_config.database.then { File.expand_path(it, Rails.root) }.to_json}, 'rb').read(16)")}
    PY

    assert_equal 0, report["exit_code"], report["stderr"]
    assert_no_match "reached", report["stdout"]
  ensure
    FileUtils.rm_f(secret)
  end

  test "what code writes outside its run never reaches the server's disk" do
    escapes = [ Rails.root.join("tmp/sandbox-escape-#{SecureRandom.hex(4)}").to_s, File.join(Dir.home, ".foreman-sandbox-escape-#{SecureRandom.hex(4)}") ]

    report = run_in(@chat, escapes.map { attempt("open(#{it.to_json}, 'w').write('x')") }.join("\n"))

    assert_equal 0, report["exit_code"], report["stderr"]
    escapes.each { assert_not File.exist?(it), "#{it} was written on the server" }
  ensure
    FileUtils.rm_f(escapes)
  end

  test "code gets none of the server's environment" do
    stub_env "FOREMAN_SANDBOX_TEST_SECRET" => "secret-key"

    report = run_in(@chat, "import os\nprint(sorted(os.environ))\nprint(os.environ.get('FOREMAN_SANDBOX_TEST_SECRET'))")

    assert_equal "None", report["stdout"].lines.last.chomp
    assert_no_match "RAILS_MASTER_KEY", report["stdout"]
  end

  test "code reaches no network, not even the machine it runs on" do
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]

    report = run_in(@chat, <<~PY)
      import socket, urllib.request
      #{attempt("socket.create_connection(('127.0.0.1', #{port}), timeout=3)")}
      #{attempt("urllib.request.urlopen('http://127.0.0.1:#{port}/', timeout=3)")}
      #{attempt("socket.getaddrinfo('rubygems.org', 443)")}
    PY

    assert_equal 0, report["exit_code"], report["stderr"]
    assert_no_match "reached", report["stdout"]
    assert_raises(IO::WaitReadable) { server.accept_nonblock }
  ensure
    server&.close
  end

  test "code that runs past its time is stopped, and the model is told, or told that macOS couldn't tear the run down" do
    report = with_sandbox("QuickSandbox") { run_in(@chat, "while True: pass") }

    assert_match(/ran past its time limit|timed out/, report["error"])
  end

  test "a sandbox that fails is the run's failure, and the answer goes on" do
    report = with_sandbox("BrokenSandbox") { run_in(@chat, "print(1)") }

    assert_equal "The sandbox failed: Seatbelt: process timed out, but teardown failed", report["error"]
  end

  test "code that uses up its CPU time is stopped, and the model is told" do
    report = with_sandbox("FrugalSandbox") { run_in(@chat, "while True: pass") }

    assert_equal "The code used up its CPU time and was stopped", report["error"]
  end

  test "code that takes more memory than it may fails to get it" do
    skip "macOS refuses memory limits; CI runs this on Linux" unless RUBY_PLATFORM.include?("linux")

    report = with_sandbox("FrugalSandbox") { run_in(@chat, "x = bytearray(512 * 1024 * 1024)\nprint('allocated')") }

    assert_no_match "allocated", report["stdout"]
    assert_match "MemoryError", report["stderr"]
  end

  test "code can't make a sandbox of its own" do
    skip "user namespaces are Linux's; CI runs this on Linux" unless RUBY_PLATFORM.include?("linux")

    report = run_in(@chat, "import subprocess\nprint(subprocess.run(['unshare', '-U', 'true']).returncode)")

    assert_not_equal "0", report["stdout"].strip
  end

  test "the files a run makes come back to its own chat only" do
    other = users(:mike_acme).chats.start("Another chat", model: ChatModel.default_for(users(:mike_acme)))

    run_in(@chat, CHART)

    assert_equal [ "chart.png" ], @chat.made_files.values.flatten.map { it.filename.to_s }
    assert_empty other.made_files
    assert_equal [ @chat.id ], Message.where(id: ActiveStorage::Attachment.where(record_type: Message.name).where.not(record_id: Message.questions.select(:id)).select(:record_id)).distinct.pluck(:chat_id)
  end

  private
    def run_in(chat, code)
      stub_replies run_code(code), "OK."
      respond(chat)
      assert chat.reload.idle?, chat.reply_error
      code_report
    end

    def attempt(expression)
      "try:\n    #{expression}\n    print('reached', #{expression.to_json})\nexcept Exception as error:\n    print('refused', type(error).__name__)"
    end
end
