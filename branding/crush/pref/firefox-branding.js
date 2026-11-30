/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

// Crush Browser branding-specific preferences.

pref("startup.homepage_override_url", "");
pref("startup.homepage_welcome_url", "");
pref("startup.homepage_welcome_url.additional", "");

// Manual release pages (auto-updater binary is disabled in mozconfig).
pref("app.update.interval", 86400);
pref("app.update.promptWaitTime", 86400);
pref("app.update.url.manual", "https://github.com/ARTELIERCORP/crush-browser/releases");
pref("app.update.url.details", "https://github.com/ARTELIERCORP/crush-browser/releases");
pref("app.update.checkInstallTime.days", 2);
pref("app.update.badgeWaitTime", 0);

// Allow DevTools console pasting without requiring 5-step self-XSS unlock.
pref("devtools.selfxss.count", 5);
