class WorkshopPreviewPublisher
  class VerificationError < StandardError; end

  def self.call(sponsor_id, upload_id)
    sponsor = Sponsor.find_by(id: sponsor_id, avatar_upload_id: upload_id)
    return :stale unless upload_id && sponsor && sponsor[:avatar].present?

    new(sponsor).call
  end

  def initialize(sponsor)
    @sponsor = sponsor
    @preview = WorkshopPreviewUploader.new(sponsor)
  end

  def call
    return :valid if @preview.published?

    @preview.store!(filename: "#{SecureRandom.uuid}.png", tempfile: StringIO.new(render), content_type: 'image/png')
    verify!
    return :published if publish

    @preview.remove!
    :stale
  end

  private

  def verify!
    return if @preview.verified?

    raise VerificationError, 'The public workshop preview is not a valid 1200 × 1200 PNG.'
  rescue StandardError
    @preview.remove!
    raise
  end

  def publish
    row = Sponsor.where(id: @sponsor.id, avatar_upload_id: @sponsor.avatar_upload_id,
                        workshop_preview_key: @sponsor.workshop_preview_key)
    # Compare and publish in one write, without sponsor callbacks or timestamp changes.
    row.update_all(workshop_preview_key: @preview.identifier).positive? # rubocop:disable Rails/SkipsModelValidations
  rescue ActiveRecord::ActiveRecordError
    raise unless committed?

    true
  end

  def committed?
    # Wait for the write to finish. A superseded key may still belong to a cached link.
    current = Sponsor.uncached { Sponsor.lock.find_by(id: @sponsor.id) }
    return false unless current && current.avatar_upload_id == @sponsor.avatar_upload_id
    return true if current.workshop_preview_key == @preview.identifier

    @preview.remove! if current.workshop_preview_key == @sponsor.workshop_preview_key
    false
  end

  def render
    Tempfile.create('logo', binmode: true) do |file|
      file.write(@sponsor.avatar.read)
      file.flush
      WorkshopPreviewProcessor.call(file.path)
    end
  end
end
