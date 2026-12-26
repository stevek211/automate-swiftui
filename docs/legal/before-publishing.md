# Before publishing the privacy policy and terms

Internal notes. Don't publish this file. The two documents describe the code on `main`, including uncommitted changes, as of 2026-12-24. They are drafts, not legal advice; have a lawyer review them.

## Fill in

- `[EFFECTIVE DATE]`
- `[LEGAL NAME]`: you, or your company if you have one
- `[MAILING ADDRESS]`, `[PHONE NUMBER]`, `[CONTACT EMAIL]`: these will be public
- `[STATE]`, `[COUNTY AND STATE]`: whose law and courts apply
- The app name: the documents say Reevvv, the name under the icon. The app's own text says AutoMate.

## Make these true before release

- [ ] **Turn Amplitude on at launch.** It is fully off for now, but the policy already describes it (sections 1, 2, 3, 5, 6 and 7). Set `isEnabled = true` in `AnalyticsService.swift`, and first hide the Account and document screens from session recordings. If you launch without it, take it out of the policy.
- [ ] **Deploy `delete-account` to prod.** The policy promises in-app deletion.
- [ ] **Have a way to delete Amplitude data** when someone emails. In-app deletion doesn't touch it.
- [ ] **Make the links work.** Terms, Privacy Policy and Contact us are plain text or do nothing in `OnboardingView`, `SignUpView` and `SettingsView`.
- [ ] **Host both documents** on public web pages, change the Privacy Policy link in the terms to its web address, and add the privacy link in App Store Connect.
- [ ] **Match the App Store privacy answers** to the policy.
- [ ] **Check the reminder wording.** Section 4 of the policy says "maintenance reminders". The app only sends reminders to update the odometer; the "maintenance due" setting doesn't schedule anything yet.
- [ ] **Ask a lawyer about the car pictures.** They are made with OpenAI and show branded cars. Some reference photos are CC BY-SA; see section 10 of `docs/car-images.md`.

## When online backup ships (`online-backup` branch)

Privacy policy:

- Section 1, replace the "stored locally" bullet: "Your service history and documents are stored on your device and backed up to our servers so you can restore them on a new device. Some information displayed on screen may be captured through session recordings."
- Section 2, Vehicle Information, add: "Service history, including repair costs, service providers and notes", "Documents and photos you add, including receipts, insurance cards and vehicle registration", "Your maintenance checklist and schedule".
- Section 3: keep only app preferences as device-only, and remove "We do not upload these files or detailed service records to our servers as part of these features."
- Section 5, Supabase row: add "service history and documents".
- Section 7: add service history and documents to the table. Say that deleted ones may stay on our servers until the account is deleted, unless the code is changed to erase them sooner.

Terms, section 5, replace the last paragraph: "**Keep your own copies of important records.** We back up service history and documents, but backups can fail or be incomplete."

## When Ask your manual ships (`ask-your-manual` branch)

Privacy policy:

- Section 2, add: "**Questions About Your Manual.** We save your question and its answer with the type of vehicle, not your name. We also record how many questions your account asks each day and which answers you report. Saved answers may be shown to other users who ask the same thing about the same type of vehicle, so don't include personal information in a question."
- Section 5, Perplexity row: add "questions you ask about your manual". Under Artificial Intelligence, say that questions are sent too.

Terms, section 4: add "**Answers about your manual are written by AI and can be wrong.** Check the manual page before relying on one."
