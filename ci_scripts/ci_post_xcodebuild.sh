#!/bin/sh
# Xcode Cloud runs this after each build. Sends Sentry the map from a crash back to our lines of code.
# Needs the Xcode Cloud variables SENTRY_AUTH_TOKEN (mark it secret), SENTRY_ORG and SENTRY_PROJECT. Never fails a build.
[ -d "$CI_ARCHIVE_PATH/dSYMs" ] || exit 0
if [ -z "$SENTRY_AUTH_TOKEN" ] || [ -z "$SENTRY_ORG" ] || [ -z "$SENTRY_PROJECT" ]; then
  echo "warning: crash reports will have no line numbers: the Sentry variables aren't set in Xcode Cloud"
  exit 0
fi
brew install getsentry/tools/sentry-cli && sentry-cli debug-files upload "$CI_ARCHIVE_PATH/dSYMs" \
  || echo "warning: crash reports for this build will have no line numbers: the upload to Sentry failed"
exit 0
