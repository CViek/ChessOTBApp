# User-created groups implementation plan

> Execute inline in the current corrections branch. The user's December 5 request overrides Phase 9's operator-only creation restriction. Preserve the rest of Phase 9 and existing corrections. No commits, push or hosted deployment are requested.

**Goal:** Users create, find, edit and remove their own nearby group listings, with the creator as designated contact. Existing group discovery, contact messaging, introductions and individual proposals continue to work. Membership, group chat and events remain out of scope.

**Design:** Discover → Groups offers Create Group and My Groups. A form collects name (1–120 characters), description (1–2000 characters; multiline allowed) and a selected named US area through the existing inline autocomplete. The creator is assigned server-side as contact; clients cannot nominate another owner/contact. My Groups works independently of the current search radius. Ownership, approximate area and version metadata are returned to the owner for editing. Other users retain contact/message functionality. Remove uses a centered confirmation and preserves individual conversations/meetings. Group introductions remain operator-maintained and omitted when absent.

1. Add failing Swift coverage for draft normalization, creation transport/account identity, retry identity and owned listing loading; add failing transaction-scoped SQL tests for ownership, retries, stale edits, discovery and removal.
2. Add migration 015: creator/version metadata, authenticated create/update/remove/owned-list RPCs, fixed server-side identity, existing read projections extended for owners. Keep raw tables/private operator imports inaccessible to clients; preserve existing listings and operator workflows.
3. Add GroupDraft, GroupEditorViewModel and service methods. Retry uncertain saves using an immutable draft and stable request ID. Add GroupEditorView with live searchable area, multi-result scrolling and collapse on selection; no keyboard toolbar.
4. Wire Create Group, My Groups and owner Edit/Remove into current Discover/detail navigation. Preserve unavailable contacts, genuine introduction links, explicit meeting acceptance and rating-independent group filtering.
5. Apply migration locally without reset; verify focused Swift and SQL tests, Debug/Release builds and a focused local UI creation/detail/message/edit/remove journey. Update implementation.md, Phase 9 record and listing-maintenance instructions to reflect the new supported creation model.

**Validation commands:** xcodebuild focused Groups/Discovery/AreaAutocomplete tests and relevant UI test using the existing local simulator; bundled psql runs groups.test.sql and user_groups.test.sql with ON_ERROR_STOP and transaction rollback; simulator Release build. No production fixtures or real user contact is needed.

## Completion evidence

All five steps are complete. The final focused Swift run passed 37 tests; SQL passed 27 new user-group assertions plus the 21 existing group assertions. The local UI lifecycle test passed after correcting a navigation destination conflict between created-group navigation and My Groups links. Final Debug and Release builds passed. Existing operator listings, contact/introduction routing, player-rating isolation and previous chat/filter/keyboard corrections were retained. Migration 015 is applied locally; hosted deployment remains outside the requested work.
