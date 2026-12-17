class WorkshopPreviewMaintenance
  def self.call(write: false, sponsor_id: nil)
    scope = Sponsor.unscoped.where.not(avatar: [nil, ''])
    scope = scope.where(id: sponsor_id) if sponsor_id
    maintenance = new(write:)
    counts = Hash.new(0)
    scope.find_each(batch_size: 100) do |sponsor|
      status = maintenance.process(sponsor)
      counts[status] += 1
      yield sponsor, status if block_given?
    end
    counts
  end

  def initialize(write:)
    @write = write
  end

  def process(sponsor)
    return inspect_preview(sponsor) unless @write

    upload_id = sponsor.avatar_upload_id || assign_id(sponsor)
    return :stale unless upload_id

    WorkshopPreviewPublisher.call(sponsor.id, upload_id)
  rescue StandardError => e
    upload_id ||= sponsor.avatar_upload_id
    warn "sponsor_id=#{sponsor.id} upload_id=#{upload_id} error=#{e.class}"
    Rails.error.report(e, context: { sponsor_id: sponsor.id, upload_id: })
    :failed
  end

  private

  def inspect_preview(sponsor)
    return :legacy unless sponsor.avatar_upload_id
    return :missing unless sponsor.workshop_preview_key

    WorkshopPreviewUploader.new(sponsor).published? ? :valid : :broken
  end

  def assign_id(sponsor)
    id = SecureRandom.uuid
    legacy = Sponsor.where(id: sponsor.id, avatar: sponsor[:avatar], avatar_upload_id: nil)
    # Claim only the unchanged legacy upload without modifying its timestamps.
    id if legacy.update_all(avatar_upload_id: id).positive? # rubocop:disable Rails/SkipsModelValidations
  end
end
