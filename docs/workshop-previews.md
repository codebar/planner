# Workshop logo previews

The worker creates a square PNG after a sponsor uploads a logo. After three failed attempts, use the backfill task to retry. The task also prepares previews for older uploads. It does not change sponsor timestamps, original logos or thumbnails.

## Prepare existing logos

Record the start time in UTC. Deploy the nullable sponsor columns first. Deploy the application and job code next. Make sure that Heroku Scheduler runs `rake jobs:workoff` every ten minutes. Wait until all old processes stop.

### Reconcile uploads from the deployment window

Old processes can replace a logo without a new upload ID. The audit checks the file format and dimensions. It cannot detect a valid PNG for an old logo.

Run this query in `psql`. Enter the UTC start time in the format `YYYY-MM-DD HH:MM:SS`.

```sql
\prompt 'Deployment start (UTC): ' started
SELECT id, updated_at, avatar, avatar_upload_id, workshop_preview_key
FROM sponsors
WHERE updated_at >= :'started'::timestamp
  AND (NULLIF(avatar, '') IS NOT NULL OR avatar_upload_id IS NOT NULL OR workshop_preview_key IS NOT NULL)
ORDER BY id;
```

Compare the original and preview for each candidate, even if the row has an upload ID. Include any other uploads from the deployment logs. A null ID on an existing logo needs only the normal backfill.

For a confirmed mismatch, get approval before you clear the stale reference. Enter the exact values from the query above. Leave the key blank for a pending preview.

```sql
\prompt 'Sponsor ID: ' sponsor
\prompt 'Updated at (UTC, include fractional seconds): ' changed
\prompt 'Upload ID: ' upload
\prompt 'Preview key: ' preview
UPDATE sponsors
SET avatar_upload_id = NULL, workshop_preview_key = NULL
WHERE id = :'sponsor'::integer
  AND updated_at = :'changed'::timestamp
  AND avatar_upload_id = :'upload'::uuid
  AND workshop_preview_key IS NOT DISTINCT FROM NULLIF(:'preview', '')
RETURNING id;
```

If the update returns no row, inspect the current upload again. For a sponsor with a logo, run the targeted retry below.

### Backfill

Run a read-only count:

```sh
bundle exec rake workshop_previews:backfill
```

The dry run counts sponsors with no upload ID (`legacy`) or no preview key (`missing`). It checks each published file and counts it as `valid` or `broken`. It does not process source images.

Review the counts. Get approval before production writes. Test one sponsor with the targeted retry below before the full backfill. Replace 42 with the same sponsor ID. Make sure that the URL points to the expected public bucket and path:

```sh
SPONSOR_ID=42 bundle exec rails runner '
  sponsor = Sponsor.find(ENV.fetch("SPONSOR_ID"))
  preview = WorkshopPreviewUploader.new(sponsor)
  abort "Preview unavailable" unless preview.published?
  puts preview.url
'
```

Fetch the URL without credentials. Require HTTP 200 and `Content-Type: image/png`. For an approved test upload, make sure that a preview key appears within 15 minutes. If the key stays blank, inspect the scheduler and job logs.

Run the full backfill:

```sh
EXECUTE=1 bundle exec rake workshop_previews:backfill
```

The task processes up to 100 sponsors per batch. It skips valid previews and publishes each new image at a unique path. A concurrent change can cause a `stale` result. The task reports the sponsor ID and exits with a nonzero status for stale or failed attempts.

## Retry and audit

The job reports each failure through `Rails.error`. The third failure sends a `Workshop preview retries exhausted` warning to Rollbar. Delayed Job does not retain a failed row for this alert.

Check the source logo and storage access for each failure. Correct the cause before a retry. Replace 42 with the reported sponsor ID:

```sh
SPONSOR_ID=42 EXECUTE=1 bundle exec rake workshop_previews:backfill
```

Repeat the full backfill. Make sure that it reports only valid previews. Run the read-only audit without a sponsor filter:

```sh
bundle exec rake workshop_previews:audit
```

The audit checks that each current logo has a public 1200 × 1200 PNG. It returns a nonzero status for missing or invalid previews and request errors. Do not switch workshop metadata until the audit passes.

## Roll back before the metadata switch

Stop the backfill. Restore the previous upload code and record the time in UTC. Keep the job code available until the queue drains. Keep both database columns and all published files.

Before the next release, identify uploads from the rollback window. After all old processes stop, repeat the reconciliation from that time. Repeat the backfill and audit before the metadata switch.
