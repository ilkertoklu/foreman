module Initials
  def initials
    name.to_s.split.values_at(0, -1).compact.uniq.map { it[0] }.join.upcase
  end
end
