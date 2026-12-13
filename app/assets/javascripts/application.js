// This is a manifest file that'll be compiled into application.js, which will include all the files
// listed below.
//
// Any JavaScript/Coffee file within this directory, lib/assets/javascripts, vendor/assets/javascripts,
// or vendor/assets/javascripts of plugins, if any, can be referenced here using a relative path.
//
// It's not advisable to add code directly here, but if you do, it'll appear at the bottom of the
// compiled file.
//
// Read Sprockets README (https://github.com/sstephenson/sprockets#sprockets-directives) for details
// about supported directives.
//
//= require jquery
//= require popper
//= require bootstrap
//= require rails-ujs
//= require activestorage
//= require chosen.jquery
//= require feedback-rating
//= require subscriptions-toggle
//= require chapter-contact-audience
//= require add-all-chapters
//= require invitations
//= require admin/invitation_note
//= require admin/working_groups
//= require rsvp-close-time
//= require dietary-restrictions
//= require cocoon
//= require font_awesome5
//= require how-you-found-us

$(function() {
  $("body").removeClass("no-js");

  // Chosen for all other selects (exclude TomSelect and conditional native fields)
  // Chosen hides inputs and selects, which becomes problematic when they are
  // required: browser validation doesn't get shown to the user.
  // This fix places "the original input behind the Chosen input, matching the
  // height and width so that the warning appears in the correct position."
  // https://github.com/harvesthq/chosen/issues/515#issuecomment-474588057
  const chosenSelects = $('select').not(
    '#member_lookup_id, #meeting_invitations_member, #meeting_organisers, #chapter_contact_audience, [data-no-chosen]'
  );
  chosenSelects.on('chosen:ready', function () {
    var height = $(this).next('.chosen-container').height();
    var width = $(this).next('.chosen-container').width();

    $(this).css({
      position: 'absolute',
      height: height,
      width: width,
      opacity: 0
    }).show();
  });

  chosenSelects.chosen({
    allow_single_deselect: true,
    no_results_text: 'No results matched'
  });

  document.querySelectorAll('[data-bs-toggle="tooltip"]').forEach((el) => {
    new bootstrap.Tooltip(el);
  });
});
