# Local and hosted Supabase

Use the scheme menu beside Xcode's Run button to choose the backend, then stop and rebuild/run the app. There is no in-app backend switch.

| Scheme | Run configuration | Client configuration | Backend |
| --- | --- | --- | --- |
| ChessOTBApp | Debug | Config/Local.xcconfig | Local Supabase, when configured with start-local.sh |
| ChessOTB Hosted | Release | Config/Production.xcconfig | Shared hosted Supabase |

The Hosted scheme uses an optimized Release build, so debugging is less convenient than with Debug. Both schemes keep Test actions on Debug: integration tests are local-only. Archive uses Release and requires Production.xcconfig.

## Teammate setup for hosted development

1. Pull the branch containing these schemes and instructions.
2. Copy `Config/Production.xcconfig.example` to `Config/Production.xcconfig`.
3. Replace the key placeholder with this project's **publishable** API key, available from the project owner or Supabase API Keys settings. Never put a secret/service-role key in the iOS app.
4. Open ChessOTBApp.xcodeproj and select **ChessOTB Hosted** in the scheme menu. Choose a simulator and run. Configure your own signing team if using a physical device.
5. Create a fictional test account through the app. Select the same area and compatible discovery filters as another test account to find it.

The shared project is `gvseqeoyvyfzzjbzfjtg`, with URL `https://gvseqeoyvyfzzjbzfjtg.supabase.co`. Keep the unusual `https:/$()/` URL spelling in xcconfig files; Xcode expands it into a normal HTTPS URL.

Production.xcconfig and Local.xcconfig are ignored by Git. Every developer creates their own files. Pulling the repository alone does not provide a configured backend. Hosted app development requires neither the Supabase CLI nor a local database. Internet access is required.

As of December 3, 2026, email confirmation is disabled on the hosted project for this controlled class demo. New users can sign up without a code. This is a hosted Auth setting, not part of the SQL migrations. It does not verify ownership of email addresses. Password-reset email remains dependent on the hosted email provider/template configuration and is not covered by disabling signup confirmation. Local email confirmation remains enabled, with codes delivered to the local test mail service.

## Switching back to local

Sign out before switching environments, then stop the app. Local and hosted accounts/data are separate. They share an app bundle identifier, so switching replaces the installed build rather than installing a separate app.

For local setup on a supported Mac, use the repository's installed Node/npm toolchain and run:

```sh
tools/backend/start-local.sh
```

The script installs pinned CLI dependencies if necessary, starts the native local backend, and generates the ignored Config/Local.xcconfig. Select **ChessOTBApp** in Xcode and rebuild/run. For hosted development, switch back to **ChessOTB Hosted** and rebuild/run; no relinking or migrations are needed just to switch the app.

If startup reports that ports 54321/54322 are already in use by another Supabase stack, inspect `tools/backend/supabase.sh stack list` first. An existing branch's stack may already be running. Reuse the intended stack or deliberately stop that specific stack before starting another; do not destroy it. During this setup review, the existing `correct-phase-6` stack owned port 54322, so a full start of the `main` stack could not be verified. The version pin and resolved artifacts were verified without resetting data.

Local Supabase pins PostgreSQL `17.11.0.018` in `[local.services.database]` to preserve the existing database format. Commit config.toml and the CLI-generated lockfile together. Do not change the pin to match a hosted upgrade without planning how to preserve local data. Do not destroy/reset an existing database just to resolve a version warning. The experimental CLI can select different local stacks by Git branch; use `tools/backend/supabase.sh stack list` to locate existing data if another branch appears empty.

Do not point Local.xcconfig at the hosted project while leaving CHESSOTB_LOCAL_TESTS enabled. Existing integration tests and backend fixture scripts expect a loopback database; they do not validate the hosted deployment. Run them locally when the local backend is configured.

## Shared development and deployment

- Hosted records are shared across both developers, regardless of Git branch. Coordinate changes to demo accounts, messages, meetings, and other records.
- Keep database changes in new, uniquely versioned files under supabase/migrations, with related Swift changes in the same pull request. Do not edit migrations already applied to the shared database.
- Test database migrations locally before one designated teammate deploys reviewed changes. Keep SQL functions and response fields compatible with app builds already in use.
- Git push shares source files; it does not deploy SQL, change hosted Auth settings, distribute an app build, or copy database records. Git revert also does not undo a deployed migration.
- Do not push the full local config.toml to the hosted project: it includes local-specific Auth and service settings. Use the dashboard or a narrowly scoped config update for hosted settings, and document the change.
- The local presentation seed script deliberately refuses hosted targets. Create initial hosted demo users through signup; do not remove that restriction merely to populate the shared project.

From the repository root, the designated deployer uses the pinned CLI:

```sh
tools/backend/supabase.sh login
tools/backend/supabase.sh link --project-ref gvseqeoyvyfzzjbzfjtg
tools/backend/supabase.sh db push --remote --dry-run
```

Review the target and pending migrations, then deploy them:

```sh
tools/backend/supabase.sh db push --remote
```

A publishable client key does not grant deployment access. The deployer needs the appropriate Supabase organization/project access and CLI login. Your teammate does not need that access just to run the app.

Before a demo, verify signup/profile persistence, discovery, messaging, friendships, and meeting invitations using two hosted accounts. A successful build alone does not validate those network flows.
