# frozen_string_literal: true

module Cancellable
  extend ActiveSupport::Concern

  included do
    belongs_to :cancelled_by, class_name: 'Member', optional: true, inverse_of: false

    scope :not_cancelled, -> { where(cancelled_at: nil) }
    scope :cancelled, -> { where.not(cancelled_at: nil) }
  end

  def cancelled?
    cancelled_at.present?
  end

  def cancellable?
    !cancelled? && date_and_time&.future? == true
  end

  def cancellation_confirmation_phrase
    "CANCEL #{id}"
  end

  def rsvp_available?
    !cancelled? && super
  end

  def check_in_open?
    !cancelled? && super
  end
end
