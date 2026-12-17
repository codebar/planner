require 'rails_helper'

RSpec.feature 'Viewing a workshop page' do
  context 'when a visitor' do
    before do
      visit workshop_path(workshop)
    end

    context 'when workshop' do
      let(:workshop) { Fabricate(:workshop) }

      describe '#details' do
        scenario 'workshop and page title' do
          expect(page).to have_title("Workshop at #{workshop.host.name} - #{humanize_date(workshop.date_and_time)}")
          expect(page).to have_text("Workshop at #{workshop.host.name}")
        end

        scenario 'venue name and address' do
          within '#venue' do
            expect(page).to have_text(workshop.host.name)

            within '#address' do
              expect(page).to have_text(workshop.host.address.street)
              expect(page).to have_text(workshop.host.address.city)
            end
          end
        end

        include_examples 'viewing workshop details'

        scenario 'the original logo remains in the metadata after a preview is ready' do
          host = workshop.host
          expect(WorkshopPreviewPublisher.call(host.id, host.avatar_upload_id)).to eq(:published)
          visit workshop_path(workshop)

          images = all("meta[property='og:image']", visible: false).map { |tag| tag[:content] }
          expect(images).to eq([URI.join(current_url, "/uploads/sponsor/#{host.id}/#{host[:avatar]}").to_s])
        end

        scenario 'link preview meta tags' do
          og_title = find("meta[property='og:title']", visible: false)[:content]
          expect(og_title).to eq("Workshop at #{workshop.host.name} - #{humanize_date(workshop.date_and_time)}")

          images = all("meta[property='og:image']", visible: false).map { |tag| tag[:content] }
          expect(images).to eq([URI.join(current_url, workshop.host.avatar.url).to_s])
        end
      end

      describe '#actions' do
        include_examples 'viewing workshop actions'
      end
    end

    context 'with a virtual workshop' do
      let(:workshop) { Fabricate(:virtual_workshop_sponsored, description: Faker::Lorem.sentence) }

      describe '#details' do
        scenario 'workshop and page title' do
          expect(page)
            .to have_title("Virtual workshop for #{workshop.chapter.name} 🌐 #{humanize_date(workshop.date_and_time)}")
          expect(page).to have_text("Virtual workshop for #{workshop.chapter.name}")
        end

        scenario 'workshop info' do
          within '*[data-test=workshop-info]' do
            expect(page).to have_text('Participate in our online workshops')
            expect(page).to have_text('Our virtual workshops take place online')

            within '.description' do
              expect(page).to have_text(workshop.description)
            end
          end
        end

        include_examples 'viewing workshop details'

        scenario 'link preview meta tags use the fallback image' do
          fallback = ActionController::Base.helpers.image_path('codebar-social.jpg')
          images = all("meta[property='og:image']", visible: false).map { |tag| tag[:content] }
          expect(images).to eq([URI.join(current_url, fallback).to_s])
        end
      end

      describe '#actions' do
        include_examples 'viewing workshop actions'
      end
    end
  end

  context 'when member' do
    include_examples 'member viewing workshop', :workshop, :student, :banned_student
    include_examples 'member viewing workshop', :virtual_workshop, :student, :banned_student
  end
end
