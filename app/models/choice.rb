Choice = Data.define(:label, :note, :short) do
  def initialize(label:, note: nil, short: label) = super
end
