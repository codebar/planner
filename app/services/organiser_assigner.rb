class OrganiserAssigner
  def self.validation_error(resource, submitted_ids, eligible: nil)
    return 'organiser_ids must be an array of ids' unless submitted_ids.nil? || submitted_ids.is_a?(Array)

    ids = normalise_ids(ids_from(submitted_ids.to_a))
    return 'Select valid organisers.' if ids.nil?
    return if ids.empty?

    member_error(ids) || eligibility_error(eligible || resource.eligible_organisers, ids)
  end

  def self.normalise_ids(raw_ids)
    return unless raw_ids.all? { |id| valid_id?(id) }

    raw_ids.map(&:to_i).uniq
  end

  def self.member_error(ids)
    missing_ids = ids - Member.where(id: ids).pluck(:id)
    "Unknown organiser IDs: #{missing_ids.join(', ')}" if missing_ids.any?
  end

  def self.eligibility_error(eligible, ids)
    'Select valid organisers.' unless (ids - eligible.pluck(:id)).empty?
  end

  def self.ids_from(submitted_ids)
    submitted_ids.reject(&:blank?)
  end

  def self.valid_id?(id)
    (id.is_a?(String) || id.is_a?(Integer)) && id.to_s.match?(/\A[1-9]\d*\z/)
  end

  private_class_method :member_error, :eligibility_error, :normalise_ids, :valid_id?

  def initialize(resource, submitted_ids, default_ids: nil, eligible: nil)
    @resource = resource
    @submitted_ids = submitted_ids
    @default_ids = default_ids
    @eligible = eligible
  end

  def call
    error = self.class.validation_error(@resource, @submitted_ids, eligible: @eligible)
    raise ArgumentError, error if error

    Member.transaction { assign_roles }
  end

  private

  def assign_roles
    return grant_defaults if blank_submission? && default_ids.any?
    return if @submitted_ids.nil?
    return revoke_other_organisers([]) if blank_submission?

    desired_ids = self.class.ids_from(@submitted_ids).map(&:to_i)
    grant(resolve_members(desired_ids))
    revoke_other_organisers(desired_ids)
  end

  def blank_submission?
    @submitted_ids.nil? || self.class.ids_from(@submitted_ids).empty?
  end

  def default_ids
    Array(@default_ids).reject(&:blank?).map(&:to_i)
  end

  def grant_defaults
    grant(resolve_members(default_ids))
  end

  def resolve_members(ids)
    members = Member.where(id: ids).index_by(&:id)
    missing_ids = ids - members.keys
    raise ArgumentError, "Unknown organiser IDs: #{missing_ids.join(', ')}" if missing_ids.any?

    members.values
  end

  def grant(members)
    members.each { it.add_role(:organiser, @resource) }
  end

  def revoke_other_organisers(desired_ids)
    (@resource.organisers.pluck(:id) - desired_ids).each do |id|
      Member.find(id).revoke(:organiser, @resource)
    end
  end
end
