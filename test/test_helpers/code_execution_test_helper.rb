module CodeExecutionTestHelper
  CHART = <<~PY
    import struct, zlib
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    with open("chart.png", "wb") as file:
        file.write(b"\\x89PNG\\r\\n\\x1a\\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0)) +
                   chunk(b"IDAT", zlib.compress(b"\\x00\\xff\\x00\\x00")) + chunk(b"IEND", b""))
  PY

  def run_code(code)
    tool_call(:run_code, language: "python", code: code)
  end

  def code_report(tool_call = RubyLLM::ActiveRecord::ToolCall.where(name: "run_code").order(:id).last)
    tool_call.result.code_report
  end

  def with_sandbox(sandbox)
    original, RubyLLM.config.sandbox = RubyLLM.config.sandbox, sandbox
    yield
  ensure
    RubyLLM.config.sandbox = original
  end
end
