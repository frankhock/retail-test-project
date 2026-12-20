module Pageable
  include Pagy::Method

  private

  def paginate(collection, page_key:, limit: 50)
    pagination, records = pagy(:offset, collection, page_key:, limit:)
    return pagination, records if pagination.page <= pagination.last

    pagy(:offset, collection, page_key:, limit:, page: pagination.last, count: pagination.count)
  end
end
