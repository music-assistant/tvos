# Privacy Policy — Music Assistant for Apple TV

**Last updated: 27 December 2026**

This policy applies to the official Music Assistant app for **Apple TV** (tvOS).

---

## The short version

- **We collect nothing about you.** No analytics, no usage profiling, no telemetry, no advertising identifiers.
- **No ads, ever.**
- **No third-party data sharing.** The app ships with **no** analytics, crash-reporting, or advertising SDKs.
- **Your music data stays on your server.** Your library, listening, and playback all live on the Music Assistant server *you* run. The app is a screen and a remote control for it.
- **What the app stores stays on your Apple TV.** Your server's address and your sign-in are kept on the device and are not synced to iCloud.

The app talks to *your* Music Assistant server — which you own and control — and to **nothing of ours**.

---

## Who we are

This is the official Apple TV app for the [Music Assistant](https://music-assistant.io) project — an open-source media library manager that you run on your own hardware (a Raspberry Pi, NAS, home server, etc.). The app is published and maintained by the Music Assistant project.

**Questions about this policy or your privacy?** See **[Contact](#contact)** below.

---

## What the app stores on your Apple TV

The app saves a small amount of data on your Apple TV. **None of it is sent to us.**

| Category | What is stored | Why |
|---|---|---|
| **Your server** | The address, name and ID of the Music Assistant server you chose | To reconnect to your server without choosing it again |
| **Sign-in** | An access token for your server, in the Keychain of the Apple TV | To stay signed in. Your password is never stored |
| **Artwork cache** | Album, artist and playlist artwork, up to about 128 MB | To show artwork quickly and reduce network use |
| **Diagnostic logs** | Short technical messages in the system log of the Apple TV, which can include the address of your server. Access tokens and guest codes are left out | For troubleshooting on the device. The app never sends them anywhere |

Apple TV does not back up app data, and the app does not sync anything to iCloud.

---

## What the app sends, and to whom

### 1. Your own Music Assistant server

**This is the only place your activity goes.** Depending on what you do, the app sends your server:

- Your **access token** when it connects (and your **username and password only once**, when you sign in with them, to obtain that token — the password is never stored);
- A **device name** for your Apple TV, so that you can recognize its sign-in on your server;
- **Playback commands** from the remote (play, pause, stop, next, previous, seek);
- The **text you search for** and the **music you pick** to play. When you dictate, tvOS turns your speech into text and the app receives only that text;
- The **guest code** of a screen that somebody shows on the TV from Music Assistant. It gives the TV temporary access to that one screen, and the app does not keep it.

This server is **yours**. We don't operate it and we don't receive any of this data.

### 2. Your local network

The app looks for Music Assistant servers on your local network, so that you do not have to type an address. This search stays on your network.

### 3. Album artwork from the internet

Most artwork comes from your own server. When artwork is hosted on a public service (for example, a streaming provider's or a radio station's image server), the app can fetch that image **directly** from that public address. In that case the image host sees the IP address of your Apple TV, as with loading any image on the web.

### 4. QR codes on the screen

The app draws its QR codes on the Apple TV itself. A code holds a web address only: the address guests open to join your party or quiz on **your** server, or the address of this policy. Nothing is sent when a code is shown.

---

## What we do NOT collect

- ❌ Analytics or usage statistics
- ❌ Location data
- ❌ Contacts, calendars, photos, or files
- ❌ Microphone audio or camera images
- ❌ Advertising identifiers
- ❌ Any personal profile about you

Apple offers its own, optional sharing of crash reports with app developers, in the privacy settings of the Apple TV. If you turned that on, Apple gives us anonymous crash reports of the app. The app itself sends nothing.

---

## Permissions, and why the app asks for them

| Item | Why |
|---|---|
| **Local Network** | To find and connect to your Music Assistant server on your local network |

---

## Children's privacy

The app is not directed at children and does not knowingly collect any personal information from anyone, including children.

---

## Data retention & deletion

- The app stores everything described above **locally on your Apple TV**.
- **Sign Out** in the app's settings removes the stored access token and the saved server.
- Deleting the app removes the rest. The Keychain of the Apple TV can keep the access token of a deleted app, so sign out first to remove it.
- Any data about your music and activity lives on **your** Music Assistant server; manage or delete it there.

---

## Changes to this policy

If we change this policy, we'll update the **"Last updated"** date above and publish the new version at the same location. Significant changes will be noted in the app's release notes.

---

## Contact

- **Email:** `app@music-assistant.io`
- **Project & issues:** https://github.com/music-assistant

---

## Appendix — Apple privacy "nutrition label"

- **Data Used to Track You:** None.
- **Data Linked to You:** None.
- **Data Not Linked to You:** None.
- Summary: **Data Not Collected.**
