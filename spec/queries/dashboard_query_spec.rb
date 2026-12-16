require 'rails_helper'

RSpec.describe DashboardQuery do
  def count_queries(&block)
    queries = 0
    callback = lambda do |_name, _start, _finish, _id, payload|
      next if payload[:name] == 'SCHEMA' || payload[:cached]
      next if payload[:sql].nil? || payload[:sql].match?(/\A(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)/)

      queries += 1
    end
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &block)
    queries
  end

  def read_card_attributes
    described_class.upcoming_events.values.flatten.each do |event|
      read_chapter(event)
      read_venue(event)
      event.sponsors.each(&:name) if event.respond_to?(:sponsors)
      event.organisers.each(&:name)
      event.host if event.is_a?(Workshop)
    end
  end

  def read_chapter(event)
    event.chapter&.name if event.respond_to?(:chapter)
  end

  def read_venue(event)
    event.venue&.name if event.respond_to?(:venue)
  end

  describe '.homepage_stats' do
    it 'counts members, students, past workshops and events, and active chapters' do
      chapter = Fabricate(:chapter_with_groups)
      Fabricate(:chapter, active: false)
      Fabricate(:past_workshop, chapter:)
      Fabricate(:event, date_and_time: 3.months.ago, chapters: [chapter])
      Fabricate(:workshop, chapter:)

      expect(described_class.homepage_stats).to eq(members: 4, students: 2, events: 2, chapters: 1)
    end
  end

  describe '.upcoming_events' do
    it 'returns an empty hash when there are no upcoming events' do
      expect(described_class.upcoming_events).to eq({})
    end

    it 'includes upcoming events and meetings alongside workshops' do
      workshop = Fabricate(:workshop)
      event = Fabricate(:event)
      meeting = Fabricate(:meeting)

      result = described_class.upcoming_events

      expect(result.values.flatten).to include(workshop, event, meeting)
    end

    it 'loads each workshop host when workshops have multiple sponsors and organisers' do
      chapter = Fabricate(:chapter)
      additional_sponsor = Fabricate(:sponsor)
      host = Fabricate(:sponsor)
      organisers = Fabricate.times(2, :member)
      workshops = Fabricate.times(16, :workshop_no_sponsor, chapter:)

      workshops.each do |workshop|
        Fabricate(:workshop_sponsor, workshop:, sponsor: additional_sponsor)
        Fabricate(:workshop_sponsor, workshop:, sponsor: host, host: true)
        organisers.each { |organiser| organiser.add_role(:organiser, workshop) }
      end

      result = described_class.upcoming_events

      expect(result.values.flatten.select { |event| event.is_a?(Workshop) }.map(&:host))
        .to all(eq(host))
    end

    it 'does not add per-card queries as the number of workshops grows' do
      chapter = Fabricate(:chapter)
      host = Fabricate(:sponsor)
      additional_sponsor = Fabricate(:sponsor)
      organiser = Fabricate(:member)

      build_workshops = lambda do |count|
        count.times do
          workshop = Fabricate(:workshop_no_sponsor, chapter:)
          Fabricate(:workshop_sponsor, workshop:, sponsor: additional_sponsor)
          Fabricate(:workshop_sponsor, workshop:, sponsor: host, host: true)
          organiser.add_role(:organiser, workshop)
        end
      end

      build_workshops.call(1)
      read_card_attributes
      one_card = count_queries { read_card_attributes }

      build_workshops.call(3)
      four_cards = count_queries { read_card_attributes }

      expect(one_card).to be_positive
      expect(four_cards).to eq(one_card)
    end

    it 'resolves host to nil when the workshop only has non-host sponsors' do
      workshop = Fabricate(:workshop_no_sponsor)
      Fabricate(:workshop_sponsor, workshop:, sponsor: Fabricate(:sponsor), host: false)

      loaded = described_class.upcoming_events.values.flatten.find { |event| event == workshop }

      expect(loaded.host).to be_nil
    end

    it 'includes a workshop with no sponsors and resolves its host to nil' do
      workshop = Fabricate(:workshop_no_sponsor)

      loaded = described_class.upcoming_events.values.flatten.find { |event| event == workshop }

      expect(loaded).to eq(workshop)
      expect(loaded.host).to be_nil
    end

    it 'limits to exactly 3 distinct dates' do
      Fabricate(:workshop, date_and_time: 1.day.from_now)
      Fabricate(:workshop, date_and_time: 2.days.from_now)
      Fabricate(:workshop, date_and_time: 3.days.from_now)
      Fabricate(:workshop, date_and_time: 4.days.from_now)

      result = described_class.upcoming_events

      expect(result.keys.length).to eq(3)
    end

    it 'excludes past workshops' do
      Fabricate(:workshop, date_and_time: 1.month.ago)

      expect(described_class.upcoming_events).to eq({})
    end
  end

  describe '.upcoming_events_for_user' do
    def create_invited_workshops(member:, count:, host:, extra_sponsor:)
      count.times do
        workshop = Fabricate(:workshop_no_sponsor)
        Fabricate(:workshop_sponsor, workshop:, sponsor: extra_sponsor)
        Fabricate(:workshop_sponsor, workshop:, sponsor: host, host: true)
        Fabricate(:attending_workshop_invitation, member:, workshop:)
      end
    end

    def create_chapter_workshops(chapter:, count:, host:, extra_sponsor:)
      count.times do
        workshop = Fabricate(:workshop_no_sponsor, chapter:)
        Fabricate(:workshop_sponsor, workshop:, sponsor: extra_sponsor)
        Fabricate(:workshop_sponsor, workshop:, sponsor: host, host: true)
      end
    end

    def create_dated_workshops(chapter:, starts_at:, count:)
      Array.new(count) { |i| Fabricate(:workshop, chapter:, date_and_time: starts_at + i.days) }
    end

    def load_user_events_and_count_host_queries(member:, host:)
      result = nil
      queries = count_queries do
        result = described_class.upcoming_events_for_user(member)
        workshops = result.values.flatten.select { |event| event.is_a?(Workshop) }
        expect(workshops.map(&:host)).to all(eq(host))
      end

      [result, queries]
    end

    it 'returns events for the member chapters and accepted workshops' do
      chapter = Fabricate(:chapter)
      member = Fabricate(:member, groups: [Fabricate(:students, chapter:)])
      workshop = Fabricate(:workshop, chapter:)
      Fabricate(:attending_workshop_invitation, member:, workshop:)

      result = described_class.upcoming_events_for_user(member)

      expect(result.values.flatten).to include(workshop)
    end

    it 'groups cards by date and orders them by start time' do
      chapter = Fabricate(:chapter)
      member = Fabricate(:member, groups: [Fabricate(:students, chapter:)])
      second_day = Fabricate(:workshop, chapter:, date_and_time: Time.zone.local(2030, 6, 10, 18, 30))
      first_day_later = Fabricate(:workshop, chapter:, date_and_time: Time.zone.local(2030, 6, 3, 20, 0))
      first_day = Fabricate(:workshop, chapter:, date_and_time: Time.zone.local(2030, 6, 3, 18, 30))

      result = described_class.upcoming_events_for_user(member)

      expect(result.keys).to eq([first_day.date, second_day.date])
      expect(result.values.flatten).to eq([first_day, first_day_later, second_day])
    end

    it 'preloads workshop hosts for chapter workshops without growing query count' do
      chapter = Fabricate(:chapter)
      member = Fabricate(:member, groups: [Fabricate(:students, chapter:)])
      host = Fabricate(:sponsor)
      extra_sponsor = Fabricate(:sponsor)

      create_chapter_workshops(chapter:, count: 1, host:, extra_sponsor:)
      result_one, one_query_count = load_user_events_and_count_host_queries(member:, host:)
      expect(result_one.values.flatten.count { |event| event.is_a?(Workshop) }).to eq(1)

      create_chapter_workshops(chapter:, count: 3, host:, extra_sponsor:)
      result_four, four_query_count = load_user_events_and_count_host_queries(member:, host:)
      expect(result_four.values.flatten.count { |event| event.is_a?(Workshop) }).to eq(4)

      expect(four_query_count).to eq(one_query_count)
    end

    it 'preloads workshop hosts for accepted invitations without growing query count with workshop count' do
      member = Fabricate(:member)
      host = Fabricate(:sponsor)
      extra_sponsor = Fabricate(:sponsor)
      expect(member.chapters).to be_empty

      create_invited_workshops(member:, count: 1, host:, extra_sponsor:)
      result_one, one_workshop_queries = load_user_events_and_count_host_queries(member:, host:)
      expect(result_one.values.flatten.count { |event| event.is_a?(Workshop) }).to eq(1)
      expect(one_workshop_queries).to be_positive

      create_invited_workshops(member:, count: 3, host:, extra_sponsor:)
      result_four, four_workshop_queries = load_user_events_and_count_host_queries(member:, host:)
      expect(result_four.values.flatten.count { |event| event.is_a?(Workshop) }).to eq(4)
      expect(four_workshop_queries).to be_positive
      expect(four_workshop_queries).to eq(one_workshop_queries)
    end

    it 'resolves host to nil for accepted workshops with only non-host sponsors' do
      member = Fabricate(:member)
      workshop = Fabricate(:workshop_no_sponsor)
      Fabricate(:workshop_sponsor, workshop:, sponsor: Fabricate(:sponsor), host: false)
      Fabricate(:attending_workshop_invitation, member:, workshop:)

      result = described_class.upcoming_events_for_user(member)
      loaded = result.values.flatten.find { |event| event == workshop }

      expect(loaded).to eq(workshop)
      expect(loaded.host).to be_nil
    end

    it 'returns an empty hash when the member has no upcoming events' do
      member = Fabricate(:member)

      expect(described_class.upcoming_events_for_user(member)).to eq({})
    end

    it 'lists only the ten earliest chapter workshops when the chapters hold more' do
      chapter = Fabricate(:chapter)
      member = Fabricate(:member, groups: [Fabricate(:students, chapter:)])
      workshops = create_dated_workshops(chapter:, starts_at: Time.zone.local(2030, 1, 1, 9), count: 25)

      cards = described_class.upcoming_events_for_user(member).values.flatten

      expect(cards).to eq(workshops.first(10))
    end

    it 'fills the limit with chapter workshops that have several sponsors and organisers' do
      chapter = Fabricate(:chapter)
      member = Fabricate(:member, groups: [Fabricate(:students, chapter:)])
      workshops = create_dated_workshops(chapter:, starts_at: Time.zone.local(2030, 7, 1, 9), count: 12)
      workshops.each do |workshop|
        Fabricate.times(2, :workshop_sponsor, workshop:)
        Fabricate.times(2, :member).each { |organiser| organiser.add_role(:organiser, workshop) }
      end

      cards = described_class.upcoming_events_for_user(member).values.flatten

      expect(cards).to eq(workshops.first(10))
    end

    it 'counts events and the meeting towards the card limit' do
      chapter = Fabricate(:chapter)
      member = Fabricate(:member, groups: [Fabricate(:students, chapter:)])
      create_dated_workshops(chapter:, starts_at: Time.zone.local(2030, 2, 1, 9), count: 8)
      Fabricate(:event, date_and_time: Time.zone.local(2030, 2, 20, 18))
      Fabricate(:event, date_and_time: Time.zone.local(2030, 2, 21, 18))
      meeting = Fabricate(:meeting, date_and_time: Time.zone.local(2030, 2, 22, 18), ends_at: Time.zone.local(2030, 2, 22, 20))

      cards = described_class.upcoming_events_for_user(member).values.flatten

      expect(cards.size).to eq(10)
      expect(cards).not_to include(meeting)
    end

    it 'lists every card when fewer than the limit are upcoming' do
      chapter = Fabricate(:chapter)
      member = Fabricate(:member, groups: [Fabricate(:students, chapter:)])
      workshops = create_dated_workshops(chapter:, starts_at: Time.zone.local(2030, 3, 1, 9), count: 3)
      event = Fabricate(:event, date_and_time: Time.zone.local(2030, 3, 20, 18))
      meeting = Fabricate(:meeting, date_and_time: Time.zone.local(2030, 3, 21, 18), ends_at: Time.zone.local(2030, 3, 21, 20))

      cards = described_class.upcoming_events_for_user(member).values.flatten

      expect(cards.size).to eq(5)
      expect(cards).to include(*workshops, event, meeting)
    end

    it 'lists a workshop once when the member accepted invitations in two roles for it' do
      member = Fabricate(:member)
      workshop = Fabricate(:workshop, date_and_time: Time.zone.local(2030, 8, 1, 18, 30))
      Fabricate(:attending_workshop_invitation, member:, workshop:, role: 'Student')
      Fabricate(:attending_workshop_invitation, member:, workshop:, role: 'Coach')

      cards = described_class.upcoming_events_for_user(member).values.flatten

      expect(cards).to eq([workshop])
    end

    it 'lists a workshop once when it is both a chapter workshop and accepted' do
      chapter = Fabricate(:chapter)
      member = Fabricate(:member, groups: [Fabricate(:students, chapter:)])
      workshop = Fabricate(:workshop, chapter:, date_and_time: Time.zone.local(2030, 8, 10, 18, 30))
      Fabricate(:attending_workshop_invitation, member:, workshop:)

      cards = described_class.upcoming_events_for_user(member).values.flatten

      expect(cards).to eq([workshop])
    end

    it 'merges accepted and chapter workshops by start time across the limit' do
      chapter = Fabricate(:chapter)
      member = Fabricate(:member, groups: [Fabricate(:students, chapter:)])
      accepted = Array.new(4) do |i|
        workshop = Fabricate(:workshop, date_and_time: Time.zone.local(2030, 10, 2, 9) + (i * 2).days)
        Fabricate(:attending_workshop_invitation, member:, workshop:)
        workshop
      end
      workshops = Array.new(12) { |i| Fabricate(:workshop, chapter:, date_and_time: Time.zone.local(2030, 10, 1, 9) + (i * 2).days) }

      cards = described_class.upcoming_events_for_user(member).values.flatten

      expect(cards).to eq((accepted + workshops).sort_by(&:date_and_time).first(10))
    end

    it 'lists only accepted invitations when they fill the card limit' do
      chapter = Fabricate(:chapter)
      member = Fabricate(:member, groups: [Fabricate(:students, chapter:)])
      accepted = Array.new(10) do |i|
        workshop = Fabricate(:workshop, date_and_time: Time.zone.local(2030, 9, 1, 9) + i.days)
        Fabricate(:attending_workshop_invitation, member:, workshop:)
        workshop
      end
      create_dated_workshops(chapter:, starts_at: Time.zone.local(2030, 8, 1, 9), count: 5)

      cards = described_class.upcoming_events_for_user(member).values.flatten

      expect(cards).to eq(accepted)
    end

    it 'lists accepted invitations beyond the card limit' do
      member = Fabricate(:member)
      accepted = Array.new(12) do |i|
        workshop = Fabricate(:workshop, date_and_time: Time.zone.local(2030, 4, 1, 9) + i.days)
        Fabricate(:attending_workshop_invitation, member:, workshop:)
        workshop
      end

      cards = described_class.upcoming_events_for_user(member).values.flatten

      expect(cards).to eq(accepted)
    end

    it 'fills the remaining limit with the earliest chapter workshops alongside accepted invitations' do
      chapter = Fabricate(:chapter)
      member = Fabricate(:member, groups: [Fabricate(:students, chapter:)])
      accepted = Array.new(4) do |i|
        workshop = Fabricate(:workshop, date_and_time: Time.zone.local(2030, 5, 1, 9) + i.days)
        Fabricate(:attending_workshop_invitation, member:, workshop:)
        workshop
      end
      workshops = create_dated_workshops(chapter:, starts_at: Time.zone.local(2030, 6, 1, 9), count: 20)

      cards = described_class.upcoming_events_for_user(member).values.flatten

      expect(cards.size).to eq(10)
      expect(cards).to include(*accepted)
      expect(cards).to include(*workshops.first(6))
      expect(cards).not_to include(workshops[6])
    end
  end

  describe '.total_upcoming_events_count' do
    it 'returns 0 when there are no upcoming events' do
      expect(described_class.total_upcoming_events_count).to eq(0)
    end

    it 'counts upcoming workshops, events, and meetings' do
      Fabricate(:workshop)
      Fabricate(:event)
      Fabricate(:meeting)

      expect(described_class.total_upcoming_events_count).to eq(3)
    end

    it 'does not count past events' do
      Fabricate(:past_workshop)

      expect(described_class.total_upcoming_events_count).to eq(0)
    end
  end
end
