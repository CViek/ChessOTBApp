# Group membership, chat and events

User request: complete the remaining group features: joining, member lists, chat and events. This overrides Phase 9's earlier exclusion. Execute inline on corrections; preserve existing uncommitted group creation and corrections. No commit, push or hosted deployment requested.

## Product behavior

- Basic open joining: users join immediately and can leave. Group creator/designated organizer is automatically a member and cannot leave while organizing. My Groups includes created and joined groups across search areas.
- Names/profile links, chat history and events are members-only. Public discovery still shows group descriptions/contact and member counts. Leaving immediately revokes access and removes event RSVPs; existing individual conversations/meetings remain.
- Member list supports pagination and profile links. Group chat is text-only, shows sender names, supports history pagination, stable send retries and foreground-only one-second updates. It does not reuse private one-on-one conversations.
- Organizers create/edit/cancel group events. Events contain title, optional details, date/time/time zone and a selected exact address with Apple Maps link. Members see upcoming/past/cancelled events and mark Going/Not going; attendance names/counts apply to the displayed event version and edits require reconfirmation. Stale event edits/RSVPs cannot overwrite newer state.
- Joining an event does not confirm a one-on-one meeting; the existing explicit agreement flow remains independent. Group deletion also removes its membership/chat/events, with an accurate centered confirmation.

## Steps

1. Write failing SQL/Swift tests for membership/visibility/leave, chat permissions/retries/pagination and event validation/roles/versioned RSVPs. Add migration 016 with raw tables inaccessible to app roles and narrowly scoped authenticated RPCs. Backfill organizer memberships and retain operator listings.
2. Extend group transport/models; add paginated member and chat view models, stable retry state, cancellation/account-bound authorization and membership-loss handling that does not sign out an otherwise valid session.
3. Add group membership controls and Members/Chat/Events navigation; change My Groups to include joined groups. Add member list and pinned chat composer, scrolling/tap keyboard dismissal and active foreground polling.
4. Add event models, paginated list/detail/editor, exact MapKit address selection, Apple Maps link, organizer edit/cancel, version-bound Going/Not going and attendee names. Reuse native centered confirmation patterns.
5. Verify focused Swift/database checks, existing group creation/discovery regressions, a local multi-account UI membership/chat/event journey and Debug/Release builds. Update implementation.md and operations documentation. Record local-only migration status and actual verification evidence.

## Completion evidence

Membership, members, chat, events and documentation steps are implemented. The basic joining choice is immediate joining, as stated to the user. Final focused Swift verification passed 44 tests; SQL passed 87 assertions across community/user-group/existing group suites. The new two-account community UI journey passed, and the existing owner creation/edit/contact/removal journey passed on the expanded source. The first community UI attempt needed to scroll the native event form before its lower Save row was materialized; the corrected test performs that user interaction. Previous isolated failed-run group fixtures were removed without touching user/demo groups. See docs/phase-9.md for log paths and scope details.

Final source verification passed 44 focused Swift tests (`/tmp/chess-community-source-final.log`) and the Release simulator build (`/tmp/chess-community-release-final.log`). Group removal and event cancellation confirmations freeze the version shown when the action was requested; the database rejects later stale confirmations. Migration 016 is applied locally only.
