namespace :workshop do
  desc 'Send waiting list emails'

  task reminders: :environment do
    workshops = Workshop.not_cancelled.upcoming

    workshops.each do |workshop|
      waiting_list = WaitingList.by_workshop(workshop)
      if waiting_list.exists?
        InvitationManager.new.send_waiting_list_emails(workshop)
      end
    end
  end
end
