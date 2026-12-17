class Sponsor < ApplicationRecord
  include Auditor::Model
  require 'uri'

  enum :level, {
    hidden: 0, # hidden from the sponsors page but still visible on event pages
    standard: 1,
    bronze: 2,
    silver: 3,
    gold: 4,
    community: 5
  }

  has_one :address

  has_many :contacts
  has_many :meetings, -> { order(date_and_time: :desc) }, foreign_key: 'venue_id', inverse_of: :venue
  has_many :event_sponsorships, -> { includes([:event]).joins(:event).order('events.date_and_time desc') },
           class_name: 'Sponsorship', inverse_of: :sponsor
  has_many :events, through: :event_sponsorships
  has_many :workshop_sponsors, lambda {
    includes([{ workshop: :chapter }])
      .joins(:workshop)
      .order('workshops.date_and_time desc')
  },
           inverse_of: :sponsor
  has_many :workshops, through: :workshop_sponsors
  has_many :chapters, through: :workshops

  accepts_nested_attributes_for :contacts, reject_if: :invalid_contact?, allow_destroy: true
  accepts_nested_attributes_for :address

  validates :level, inclusion: { in: Sponsor.levels.keys }
  validates :name, :address, :avatar, :website, :level, presence: true
  validates :number_of_coaches, presence: true, numericality: { greater_than_or_equal_to: 0, only_integer: true }
  validates :seats, presence: true, numericality: { greater_than_or_equal_to: 0, only_integer: true }
  validate :website_is_url, if: :website?

  default_scope -> { order('updated_at desc') }
  scope :active, -> { where.not(level: 'hidden') }
  scope :with_recent_activity, lambda {
    cutoff = 4.years.ago
    recent_ws_ids = WorkshopSponsor.joins(:workshop).where('workshops.date_and_time >= ?', cutoff).select(:sponsor_id)
    recent_event_ids = Sponsorship.joins(:event).where('events.date_and_time >= ?', cutoff).select(:sponsor_id)
    where(id: recent_ws_ids).or(where(id: recent_event_ids))
  }
  scope :by_name, ->(name) { where('lower(sponsors.name) like ?', "%#{name.downcase}%") }

  scope :recent_for_chapter, lambda { |chapter|
    distinct
      .unscope(:order)
      .includes(:workshops)
      .joins(:workshops, :chapters)
      .where(chapters_sponsors: { id: chapter.id }) # TODO: figure out of there are more affected aliases
      .order('workshops.date_and_time DESC')
      .limit(6)
  }

  mount_uploader(:avatar, AvatarUploader)

  def coach_spots
    return number_of_coaches if number_of_coaches.present?

    seats.present? ? (seats / 2.0).round : nil
  end

  def self.latest
    WorkshopSponsor.order('created_at desc').limit(15).includes(:sponsor).map(&:sponsor).uniq
  end

  private

  def website_is_url
    begin
      uri = URI.parse(website)
      valid = uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)
    rescue URI::InvalidURIError
      valid = false
    end
    errors.add(:website, 'must be a full, valid URL') unless valid
  end

  def invalid_contact?(attrs)
    attrs['name'].blank? && attrs['surname'].blank? && attrs['email'].blank?
  end
end
