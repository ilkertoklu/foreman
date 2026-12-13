class Integration::Gmail < Integration
  def serve(mcp, connection)
    super
    mcp.tool Integration::Gmail::SendDraft
  end
end
