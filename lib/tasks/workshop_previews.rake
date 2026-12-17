namespace :workshop_previews do
  run = lambda do |mode|
    sponsor_id = Integer(ENV['SPONSOR_ID'], 10) if ENV['SPONSOR_ID']
    counts = WorkshopPreviewMaintenance.call(write: mode == :write, sponsor_id:) do |sponsor, status|
      next unless status == :stale || (mode == :audit && %i[legacy missing broken].include?(status))

      warn "sponsor_id=#{sponsor.id} upload_id=#{sponsor.avatar_upload_id} status=#{status}"
    end
    puts "#{mode == :dry_run ? 'DRY RUN' : mode.to_s.upcase} #{counts.map { |key, n| "#{key}=#{n}" }.join(' ')}"
    abort 'No matching sponsor logo.' if sponsor_id && counts.empty?
    abort 'Some previews need attention.' if counts[:failed].positive? || counts[:stale].positive?
    abort 'Some previews are missing or invalid.' if mode == :audit && counts.keys.any? { |key| key != :valid }
  end

  desc 'Prepare workshop previews. Set EXECUTE=1 to write or SPONSOR_ID to select one sponsor.'
  task backfill: :environment do
    run.call(ENV['EXECUTE'] == '1' ? :write : :dry_run)
  end

  desc 'Check all current workshop previews without changes'
  task audit: :environment do
    run.call(:audit)
  end
end
