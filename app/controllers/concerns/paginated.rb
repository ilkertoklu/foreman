module Paginated
  PER_PAGE = 50

  def self.page(relation, number)
    page = number.to_i.clamp(1, 10_000)
    page_and_one_more = relation.offset((page - 1) * PER_PAGE).limit(PER_PAGE + 1).to_a
    [ page_and_one_more.first(PER_PAGE), (page + 1 if page_and_one_more.size > PER_PAGE) ]
  end

  private
    def paginate(relation)
      @page = params[:page]
      records, @next_page = Paginated.page(relation, @page)
      records
    end
end
