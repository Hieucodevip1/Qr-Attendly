# QIRI, onboarding and workspace refresh

* Signed-out first launch shows a two-second QIRI introduction, with an
  immediate continue/skip choice. Signed-in users are not routed to it.
* Student/lecturer home has a movable, edge-snapping QIRI shortcut; drag
  down to hide it and restore via Me > Settings. Position and visibility
  are device preferences, not account authorization.
* QIRI questions and scoped answers are kept in memory only, up to fifty
  exchanges, while this dashboard is alive. A verified term catalog is
  required before showing retained history. Deleting requires confirmation.
  Switching school/role or account releases it; no chat data is written
  to local storage or sent to a generative AI service. The existing
  read-only intent engine and verified APIs determine answers.
* School home, timetable and attendance tabs share manual refresh; concurrent
  requests coalesce per visible panel. Temporary errors show last-loaded
  data with a stale-data warning; access errors discard it.
* Internal local-demo authentication aliases are not shown as contact email.
  Existing user profile fields (including official school email) are unchanged.
* Settings/help are available within school workspace. The final visual design
  overhaul is intentionally separate.
