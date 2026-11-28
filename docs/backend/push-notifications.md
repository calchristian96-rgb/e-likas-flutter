# Push notifications (Firebase Cloud Messaging)

From November 24, 2026 the server sends push notifications to the residents'
mobile app through Firebase Cloud Messaging (FCM, HTTP v1 API), Firebase
project `e-likas-40a9e`. Residents have no accounts, so every push goes to
a **topic**, and the app chooses which topics to listen to.

This page is for the mobile app team (sections 1 to 5) and for whoever runs
the server (section 6). Deploy steps are in `docs/deploy-2026-11.md`.

## 1. Topics

| Topic | Who listens | What arrives |
| --- | --- | --- |
| `elikas-city` | Every installed app | Emergency alerts for the whole city |
| `elikas-brgy-<barangay-slug>` | Apps whose resident chose that barangay | Emergency alerts for that barangay; Preemptive and Forced evacuation orders for that barangay |
| `elikas-test` | Only apps with the hidden test option on | The administrator's "Send test push" |

The barangay slug is the barangay name in lowercase ASCII with hyphens
(Laravel `Str::slug`): `Tula-tula Pequeño` becomes `tula-tula-pequeno`,
`San Vicente` becomes `san-vicente`, `Oma-oma` stays `oma-oma`. So
the topic is `elikas-brgy-tula-tula-pequeno`.

**Do not build the slug in the app.** `GET /api/v1/public/gis/barangay-status`
(public, no sign-in) now gives it:

```json
{
  "city_push_topic": "elikas-city",
  "barangays": [
    { "id": 54, "name": "Tula-tula Pequeño", "psgc_code": "...", "status": "normal", "label": "Normal",
      "slug": "tula-tula-pequeno", "push_topic": "elikas-brgy-tula-tula-pequeno" }
  ]
}
```

## 2. When a push is sent

| Happens on the server | Push | Topic |
| --- | --- | --- |
| CSWD sends an alert with level **Emergency** to the whole city | Yes | `elikas-city` |
| CSWD sends an **Emergency** alert to one barangay | Yes | that barangay's topic |
| CSWD records a **Preemptive evacuation** order for a barangay | Yes | that barangay's topic |
| CSWD records a **Forced evacuation** order for a barangay (also when it was Preemptive before) | Yes | that barangay's topic |
| The same order recorded again with a new note | No (an update, not a new order) | |
| Advisory or Info alert | **Never** | |
| An alert sent to one person (a test SMS to one evacuee) | **Never** (`Alert::isForPublicAudience()`) | |
| An Emergency alert whose target barangay no longer exists | **Never** (never falls back to the city topic) | |
| Watch, Flooding reported, Normal | Never | |
| Anything in a practice event (Typhoon Drill, Incoming Typhoon) | **Never** | |
| The administrator presses "Send test push" on the System page | Yes | `elikas-test` only |

Advisory and Info alerts still appear in the app's alert list
(`GET /api/v1/public/alerts`), as before; they just do not ring the phone.

## 3. What a push contains

Every push has a notification (title and body, shown by Android when the
app is in the background) and a data payload the app uses to open the right
screen. All data values are strings. A key that does not apply is left
out, never sent empty.

### Emergency alert

```json
{
  "notification": {
    "title": "Emergency: Typhoon signal 3",
    "body": "Strong winds tonight. Stay indoors.\nBuksan ang E-LIKAS para sa detalye."
  },
  "data": { "type": "alert", "event_id": "91", "barangay_slug": "bay", "alert_id": "412" }
}
```

The title is "Emergency: " and the alert title (cut at 100 characters);
the body is the alert message (cut at 160 characters), then the Filipino
line "Buksan ang E-LIKAS para sa detalye." (Open E-LIKAS for details).
`barangay_slug` only when the alert is for one barangay; `event_id` only
when the alert belongs to an event (a "General" alert has none).

### Evacuation order

```json
{
  "notification": {
    "title": "Forced evacuation: Bay",
    "body": "Forced evacuation ordered for Bay. Go to the nearest open evacuation center.\nSapilitang paglikas sa Bay. Pumunta agad sa pinakamalapit na bukas na evacuation center."
  },
  "data": { "type": "evacuation_order", "event_id": "91", "barangay_slug": "bay",
            "order": "forced_evacuation", "order_id": "1207" }
}
```

For a preemptive order: title "Preemptive evacuation: Bay", body
"Preemptive evacuation ordered for Bay. Go to the nearest open evacuation
center." and "Paunang paglikas sa Bay. Pumunta sa pinakamalapit na bukas
na evacuation center.", and `order` is `preemptive_evacuation`.

### Test push

```json
{
  "notification": {
    "title": "E-LIKAS test notification",
    "body": "This is a test. No action needed.\nIto ay pagsubok lamang. Walang kailangang gawin."
  },
  "data": { "type": "test" }
}
```

### Data keys

| Key | Values | Present for |
| --- | --- | --- |
| `type` | `alert`, `evacuation_order`, `test` | always |
| `event_id` | event id | alerts in an event, every order |
| `barangay_slug` | e.g. `tula-tula-pequeno` | barangay alerts, every order |
| `alert_id` | alert id | alerts |
| `order` | `preemptive_evacuation`, `forced_evacuation` | orders |
| `order_id` | id of the status change | orders |

### Android options

`android.priority` is `high`, `android.notification.channel_id` is
`elikas_alerts`, and the time to live is 6 hours (10 minutes for the test):
a phone that is off longer than that does not get an old order later.

## 4. What the mobile app must do

1. **Firebase in the app.** Register the Android app in the Firebase
   project `e-likas-40a9e`, add its `google-services.json` and the
   `firebase_core` and `firebase_messaging` packages. Never put the
   server's service account key in the app.
2. **Notification channel.** On start, create the Android channel
   `elikas_alerts` with high importance (sound and heads-up), named for
   example "Emergency alerts and evacuation orders". Without it Android
   uses a default low channel.
3. **Permission.** On Android 13 and later, ask for the notification
   permission (`POST_NOTIFICATIONS`), with a short reason first ("E-LIKAS
   tells you about emergency alerts and evacuation orders for your
   barangay").
4. **Subscribe to the city.** `FirebaseMessaging.instance.subscribeToTopic('elikas-city')`
   on every start (it is safe to repeat; a reinstall loses subscriptions).
5. **Subscribe to the resident's barangay.** When the resident chooses
   their barangay, subscribe to its `push_topic` from
   `GET /public/gis/barangay-status`, and keep the topic you subscribed to
   on the phone. Subscribe again on every start.
6. **Unsubscribe when the barangay changes.** First
   `unsubscribeFromTopic(<old topic>)`, then `subscribeToTopic(<new topic>)`,
   then save the new one. If the resident clears the barangay, unsubscribe
   from the old topic and keep only `elikas-city`.
7. **Hidden test option.** A hidden switch, off by default (for example:
   tap the version number on the About screen seven times to show
   "Receive test notifications"). On: `subscribeToTopic('elikas-test')`;
   off: `unsubscribeFromTopic('elikas-test')`. It is for demonstrations:
   only the administrator's "Send test push" goes to this topic.
8. **Opening the right screen** when the resident taps the notification
   (`onMessageOpenedApp`, and `getInitialMessage` when the app was closed):
   - `type = alert`: open the alerts screen and show the alert with
     `alert_id` (from `GET /public/alerts`; refresh the list first);
   - `type = evacuation_order`: open the map or the nearest open centers
     for the resident (`GET /public/evacuation-centers/nearest`), with the
     barangay's status from `GET /public/gis/barangay-status`;
   - `type = test`: open the app's home screen.
9. **When the app is open.** Android does not show the notification while
   the app is in the foreground: on `onMessage`, show it yourself (a local
   notification on the `elikas_alerts` channel, or an in-app banner) and
   refresh the alerts and statuses.
10. **Ignore unknown types** so a future type never breaks an older app.

## 5. Testing from the app side

1. Install a build with the hidden test option and switch it on.
2. Ask the administrator to press **System > Health > Send test push**.
3. The phone shows "E-LIKAS test notification" within a few seconds. In
   the foreground, check that the app shows it itself.

To try an Emergency alert or an evacuation order without residents
getting it, do not use the real topics: practice events never push, and
the test topic is the only safe one.

## 6. On the server

- **Settings** (`.env`): `PUSH_ENABLED` (default `false`: nothing is sent,
  each would-be push is recorded as "skipped"), `FIREBASE_PROJECT_ID`
  (`e-likas-40a9e`), `FIREBASE_CREDENTIALS` (full path of the service
  account JSON key, kept outside the site folder: on production
  `/home/elikas/firebase/`, owner `elikas`, mode 600). The key is never
  committed (`.gitignore` covers `secrets/`, `firebase/` and
  `*service-account*.json`), never logged, never shown on a page.
- **How it signs in.** No Firebase library: the server signs a JWT
  (RS256, with PHP's openssl) from the service account, exchanges it at
  `https://oauth2.googleapis.com/token` for an access token, keeps that
  token (encrypted, in the cache) until five minutes before it expires,
  and posts each message to
  `https://fcm.googleapis.com/v1/projects/<project>/messages:send` with
  Laravel's HTTP client. The server must reach both hosts on port 443.
- **After the response.** Alerts and orders are pushed after the page has
  its answer, so staff never wait on FCM, and a push that fails never
  blocks saving the alert or the order.
- **Every send is recorded** in the `push_sends` table: type, topic,
  title, body, data, result (`sent`, `failed`, `skipped`), the error, and
  the event, alert, barangay and sender. The System page (Health tab,
  "Push notifications") shows whether push is on, the last one sent, sent
  and failed in the last 24 hours, and the latest failure.
- **Common errors** (shown as the last failure):

  | Error | Cause |
  | --- | --- |
  | `Push is not set up: ... cannot be read` | Wrong `FIREBASE_CREDENTIALS` path, or the web user cannot read the file (owner and mode) |
  | `Google refused the push sign-in (HTTP 400: invalid_grant ...)` | The key was deleted in Google Cloud, or the server clock is wrong |
  | `FCM answered HTTP 403 PERMISSION_DENIED` | The Firebase Cloud Messaging API is not enabled for the project, or the service account lacks the messaging role |
  | `FCM answered HTTP 404 NOT_FOUND` | Wrong `FIREBASE_PROJECT_ID` |
  | `Could not reach FCM` / `Could not reach Google` | No outbound HTTPS from the server |
