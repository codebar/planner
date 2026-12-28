class Workshop < ApplicationRecord
  include DateTimeConcerns
  include Invitable
  include CheckInable
  include Listable
  include RsvpClosable
  include Cancellable

  attr_accessor :local_date, :local_time, :local_end_time, :rsvp_open_local_date, :rsvp_open_local_time,
                :rsvp_close_local_date, :rsvp_close_local_time, :selected_host_id

  resourcify :permissions, role_cname: 'Permission', role_table_name: :permission

  DELETION_WINDOW = 4.hours

  has_many :invitations, class_name: 'WorkshopInvitation'
  has_many :workshop_sponsors
  has_many :sponsors, through: :workshop_sponsors
  has_one :workshop_host, -> { where(workshop_sponsors: { host: true }) },
          class_name: 'WorkshopSponsor',
          inverse_of: :workshop
  has_one :host, through: :workshop_host, source: :sponsor
  has_many :organisers, -> { where('permissions.name' => 'organiser') }, through: :permissions, source: :members
  has_many :feedbacks
  has_many :invitation_logs, as: :loggable
  has_many :workshop_working_groups, dependent: :destroy

  belongs_to :chapter
  belongs_to :created_by, class_name: 'Member', optional: true, inverse_of: false

  default_scope { order('date_and_time DESC') }
  scope :students, -> { joins(:invitations).where(invitation: { name: 'Student', attended: true }) }
  scope :coaches, -> { joins(:invitations).where(invitations: { name: 'Coach', attended: true }) }

  validates :chapter_id, presence: true
  validates :date_and_time, :ends_at, presence: true, if: proc { |model| model.chapter_id.present? }

  validates :slack_channel, presence: true, if: :virtual?
  validates :slack_channel_link, presence: true, if: :virtual?
  validates :student_spaces, numericality: { greater_than: 0 }, if: :virtual?
  validates :coach_spaces, numericality: { greater_than: 0 }, if: :virtual?

  before_validation :set_date_and_time, :set_end_date_and_time,
                    :set_opens_at, :set_closes_at,
                    if: proc { |model| model.chapter_id.present? }
  validate :rsvp_date_time_fields_must_be_paired
  validate :rsvp_close_before_workshop_start
  validate :physical_workshop_requires_host

  def host
    workshop_host&.sponsor
  end

  def waiting_list
    WaitingList.by_workshop(self).map(&:invitation)
  end

  def waiting_list_count_for(role)
    WaitingList.by_workshop(self).where_role(role).where(auto_rsvp: true).count
  end

  def student_waiting_list
    waiting_list.select(&:for_student?)
  end

  def coach_waiting_list
    waiting_list.select(&:for_coach?)
  end

  def host?
    WorkshopSponsor.exists?(host: true, workshop: self)
  end

  def valid_host?
    host? && host.address.present?
  end

  def open_for_rsvp?
    rsvp_opens_at&.past?
  end

  def invitable_yet?
    open_for_rsvp? || invitable
  end

  def available_for_rsvp?
    invitable_yet? && rsvp_available?
  end

  # Is this person attending this event?
  def attendee?(person)
    return false if person.nil?
    raise ArgumentError, "Person should be a Member, not a #{person.class}" unless person.is_a? Member

    invitations.accepted.exists?(member_id: person.id)
  end

  # Is this person on the waiting list for this event?
  def waitlisted?(person)
    return false if person.nil?
    raise ArgumentError, 'Person should be a Member' unless person.is_a?(Member)

    WaitingList.by_workshop(self).joins(:invitation).where(workshop_invitations: { member_id: person.id }).exists?
  end

  # A workshop can be deleted within DELETION_WINDOW of being created, as long
  # as nobody has been invited to it yet.
  def deletable?
    invitations.blank? && Time.zone.now.between?(created_at, created_at + DELETION_WINDOW)
  end

  def to_s
    virtual? ? 'Virtual Workshop' : 'Workshop'
  end

  def location
    host&.address&.city
  end

  delegate :time_zone, to: :chapter

  def self.policy_class
    WorkshopPolicy
  end

  def rsvp_opens_at
    return nil unless super

    super.in_time_zone(time_zone)
  end

  def rsvp_closes_at
    return nil unless super

    super.in_time_zone(time_zone)
  end

  def effective_rsvp_closes_at
    rsvp_closes_at || super
  end

  # The last moment a member may join or leave the waiting list. The waitlist
  # goes to security at the RSVP close time, so both lists must be stable
  # after that point, and member actions freeze 3.5 hours before the start.
  def waitlist_closes_at
    [rsvp_closes_at, rsvp_freezes_at].compact.min
  end

  def waitlist_open?
    return false if cancelled?

    waitlist_closes_at > Time.zone.now
  end

  def cancellations_open?
    return false if cancelled?

    rsvp_freezes_at > Time.zone.now
  end

  def eligible_organisers
    @eligible_organisers ||= Member.where(id: eligible_organiser_ids).sort_alphabetically
  end

  def default_organisers
    @default_organisers ||= chapter_organisers
  end

  private

  # An unsaved workshop resolves its organisers association to the class-level
  # permission rows, so only a persisted roster widens eligibility.
  def eligible_organiser_ids
    chapter_ids = chapter_organisers.pluck(:id)
    return chapter_ids unless persisted?

    chapter_ids | organisers.pluck(:id)
  end

  def chapter_organisers
    chapter ? chapter.organisers : Member.none
  end

  def set_opens_at
    new_opens_at = datetime_from_fields(rsvp_open_local_date, rsvp_open_local_time)
    self.rsvp_opens_at = new_opens_at if new_opens_at
  end

  def set_closes_at
    new_closes_at = datetime_from_fields(rsvp_close_local_date, rsvp_close_local_time)
    self.rsvp_closes_at = new_closes_at if new_closes_at
  end

  def rsvp_date_time_fields_must_be_paired
    %i[rsvp_open rsvp_close].each do |prefix|
      date_field = :"#{prefix}_local_date"
      time_field = :"#{prefix}_local_time"
      date_val = public_send(date_field)
      time_val = public_send(time_field)

      next if date_val.blank? && time_val.blank?
      next if date_val.present? && time_val.present?

      if date_val.blank?
        errors.add(date_field, "must be provided together with #{prefix.to_s.humanize.downcase} time")
      else
        errors.add(time_field, "must be provided together with #{prefix.to_s.humanize.downcase} date")
      end
    end
  end

  def rsvp_close_before_workshop_start
    return unless rsvp_closes_at && date_and_time
    return if rsvp_closes_at < date_and_time

    errors.add(:rsvp_close_local_date, 'must be before the workshop start time')
  end

  def physical_workshop_requires_host
    return if virtual? || cancelled?

    host_selected = if selected_host_id.nil?
      workshop_sponsors.any? { |link| link.host && link.sponsor.present? }
    else
      selected_host_id.present?
    end
    errors.add(:host, "can't be blank") unless host_selected
  end
end
