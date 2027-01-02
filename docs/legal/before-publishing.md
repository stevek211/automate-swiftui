# Before publishing the privacy policy and terms

Internal notes. Don't publish this file. The privacy policy describes the code in pull request 4 as of 2027-01-02. The terms are from 2026-12-24. They are drafts, not legal advice; have a lawyer review them.

## Fill in

- `[EFFECTIVE DATE]`
- `[LEGAL NAME]`: you, or your company if you have one
- `[MAILING ADDRESS]`, `[PHONE NUMBER]`, `[CONTACT EMAIL]`: these will be public
- `[STATE]`, `[COUNTY AND STATE]`: whose law and courts apply

Fill them in `privacy-policy.md` and `privacy.html`, which have the same text, and in the terms.

## Make these true before release

- [ ] **Release the build without screen recording** and expire the older ones. Builds made before pull request 4 may still record the
  screen, and the policy says we don't. Then delete the recordings in Amplitude → Session Replay.
- [ ] **Keep up with deletions.** The policy promises that analytics are gone within 30 days of deleting an account. `docs/analytics.md` says how.
- [ ] **Make the links work.** Terms, Privacy Policy and Contact us are plain text or do nothing in `OnboardingView`, `SignUpView` and `SettingsView`.
- [ ] **Host both documents** on public web pages, change the Privacy Policy link in the terms to its web address, and add the privacy link in App Store Connect.
- [ ] **Match the App Store privacy answers** to the policy.
- [ ] **Update the terms for Reevvv Plus.** Section 9 says the app is free. Before buying works, describe the plans, renewal and cancelling,
  and add purchases to the policy.
- [ ] **When "maintenance due" reminders work,** add them to section 4 of the policy. Today the app only sends reminders to update the odometer.
- [ ] **Ask a lawyer about the car pictures.** They are made with Gemini or OpenAI and show branded cars. Some reference photos are CC BY-SA; see section 10 of `docs/car-images.md`.

## When online backup ships (`online-backup` branch)

Privacy policy:

- Section 1, replace the "stored locally" bullet: "Your service history and documents are stored on your device and backed up to our servers so you can restore them on a new device."
- Section 2, Vehicle Information, add: "Service history, including repair costs, service providers and notes", "Documents and photos you add, including receipts, insurance cards and vehicle registration", "Your maintenance checklist and schedule".
- Section 3: keep only app preferences as device-only, and remove the sentence that starts "We do not upload these files".
- Section 5, Supabase row: add "service history and documents".
- Section 7: add service history and documents to the table. Say that deleted ones may stay on our servers until the account is deleted, unless the code is changed to erase them sooner.

Terms, section 5, replace the last paragraph: "**Keep your own copies of important records.** We back up service history and documents, but backups can fail or be incomplete."

## When Ask your manual ships (`ask-your-manual` branch)

Privacy policy:

- Section 2, add: "**Questions About Your Manual.** We save your question and its answer with the type of vehicle, not your name. We also record how many questions your account asks each day and which answers you report. Saved answers may be shown to other users who ask the same thing about the same type of vehicle, so don't include personal information in a question."
- Section 5, Perplexity row: add "questions you ask about your manual". Under Artificial Intelligence, say that questions are sent too.

Terms, section 4: add "**Answers about your manual are written by AI and can be wrong.** Check the manual page before relying on one."
