class GenerateWorkshopPreviewJob < ApplicationJob
  queue_as :default

  rescue_from StandardError do |error|
    sponsor_id, upload_id = arguments
    Rails.error.report(error, context: { sponsor_id:, upload_id: })
    if executions < 3
      retry_job(wait: 1.minute)
    else
      Rollbar.warning('Workshop preview retries exhausted', sponsor_id:, upload_id:, error: error.class.name)
    end
  end

  def self.enqueue_for(sponsor_id, upload_id)
    return if perform_later(sponsor_id, upload_id)

    raise ActiveJob::EnqueueError
  rescue StandardError => e
    Rails.error.report(e, context: { sponsor_id:, upload_id: })
  end

  def perform(sponsor_id, upload_id)
    WorkshopPreviewPublisher.call(sponsor_id, upload_id)
  end
end
