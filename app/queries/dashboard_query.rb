class DashboardQuery
  DEFAULT_UPCOMING_EVENTS = 5
  MAX_WORKSHOP_QUERY = 10
  MAX_DASHBOARD_CARDS = 10

  def self.upcoming_events
    workshops = upcoming_workshops
    sorted_events = all_events(workshops).sort_by(&:date_and_time)

    limited_events = []
    dates_shown = 0
    prev_date = nil

    sorted_events.each do |event|
      dates_shown += 1 if event.date != prev_date
      prev_date = event.date
      break if dates_shown > 3 || limited_events.size >= DEFAULT_UPCOMING_EVENTS

      limited_events << event
    end

    limited_events.group_by(&:date)
  end

  # Accepted invitations are the member's own bookings, so they are listed even
  # when they alone exceed the card limit, which is then met from the other cards.
  def self.upcoming_events_for_user(member)
    # A member can hold accepted invitations in two roles for one workshop.
    accepted = accepted_workshops_for(member).uniq
    others = all_events(chapter_workshops_for(member) + accepted).sort_by(&:date_and_time) - accepted
    room = [MAX_DASHBOARD_CARDS - accepted.size, 0].max

    (others.first(room) + accepted).sort_by(&:date_and_time).group_by(&:date)
  end

  def self.homepage_stats
    Rails.cache.fetch(homepage_stats_cache_key, expires_in: 7.days) do
      compute_homepage_stats
    end
  end

  def self.compute_homepage_stats
    {
      members: Member.count,
      students: Member.joins(:groups).merge(Group.students).distinct.count,
      events: Workshop.past.count + Event.past.count,
      chapters: Chapter.active.count
    }
  end

  def self.homepage_stats_cache_key
    # Refresh weekly (Mon 01:00 GMT window): use current week's Monday.
    monday = Time.use_zone('UTC') { Time.zone.now.beginning_of_week(:monday) }
    monday += 1.day if Time.use_zone('UTC') { Time.zone.now } < monday + 1.hour
    "dashboard/homepage_stats/#{monday.to_date.iso8601}"
  end

  def self.total_upcoming_events_count
    workshop_count = Workshop.upcoming.count
    event_count = Event.upcoming.count
    meeting_exists = Meeting.next.present? ? 1 : 0

    workshop_count + event_count + meeting_exists
  end

  # The loads below cover exactly what the event card renders and keys its
  # fragment on: venue/host, sponsors and organisers. :sponsors already joins
  # through :sponsorships, and :organisers through :permissions, so neither
  # is loaded on its own. Workshops without organisers of their own show the
  # chapter's organisers, which the card reads through chapter.permissions.
  WORKSHOP_CARD_PRELOADS = { workshop_host: :sponsor, chapter: { permissions: :members } }.freeze

  def self.all_events(workshops)
    # Not Listable.next: it goes through unscoped, which dropped the eager load
    # that used to sit here, and it loaded every upcoming meeting to keep one.
    # For a single row, the venue and organisers each load lazily in one query,
    # which costs less than the two-step query an eager load with a limit runs.
    meeting = Meeting.upcoming.first
    events = Event.eager_load(:venue, :sponsors, :organisers).upcoming.take(DEFAULT_UPCOMING_EVENTS)

    [*workshops, *events, meeting].uniq.compact
  end
  private_class_method :all_events

  def self.upcoming_workshops
    Workshop.eager_load(:chapter, :sponsors, :organisers)
            .preload(WORKSHOP_CARD_PRELOADS)
            .today_and_upcoming
            .limit(MAX_WORKSHOP_QUERY)
            .to_a
  end
  private_class_method :upcoming_workshops

  # Workshop.upcoming orders by date_and_time ascending, so the limit keeps the
  # workshops that start soonest, which are the ones the card limit can show.
  def self.chapter_workshops_for(member)
    Workshop.upcoming
            .eager_load(:chapter, :sponsors, :organisers)
            .preload(WORKSHOP_CARD_PRELOADS)
            .where(chapter: member.chapters)
            .limit(MAX_DASHBOARD_CARDS)
            .to_a
  end
  private_class_method :chapter_workshops_for

  def self.accepted_workshops_for(member)
    member.workshop_invitations.accepted
          .joins(:workshop)
          .merge(Workshop.upcoming)
          .eager_load(workshop: %i[chapter sponsors organisers])
          .preload(workshop: WORKSHOP_CARD_PRELOADS)
          .map(&:workshop)
  end
  private_class_method :accepted_workshops_for
end
