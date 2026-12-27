# Store listing

This file holds the text of the App Store listing of the Apple TV app. The limits in the
headings are the limits of the store. The text is plain text, so the store accepts it as is.

## App Store

### Name (30 characters)

```
Music Assistant
```

### Subtitle (30 characters)

```
Your Music, Your Way
```

### Promotional text (170 characters)

```
See what plays in every room, host a party where guests pick the songs, sing along with karaoke lyrics, or run a music quiz. For your own Music Assistant server.
```

### Keywords (100 characters)

```
multiroom,now playing,party,karaoke,lyrics,quiz,jukebox,player,homeassistant,selfhosted,dashboard
```

### Description (4000 characters)

```
Music Assistant for Apple TV puts your Music Assistant server on the big screen. See what plays in every room, host a party where guests pick the songs, or run a music quiz with friends. The app is open source and comes from the Open Home Foundation.

THIS APP NEEDS A MUSIC ASSISTANT SERVER
Music Assistant is a self-hosted music library manager. It connects your music sources, from streaming services to local files, to the players in your home. Install the server first, then connect this app to it. The app is a screen and a remote control: the music plays on your Music Assistant players, not through the app.

NOW PLAYING
• Full-screen artwork, title, artist and album of what a player plays
• Progress of the track and what is up next
• Play, pause, skip and seek with the remote
• Switch to another player without leaving the screen

SEARCH
• Find songs, artists, albums, playlists and radio stations from your Apple TV
• Type, or hold the microphone button on the Siri Remote and say what you want to hear
• Pick a result to play it on any of your players

PARTY
• A QR code on the TV lets your guests add songs from their phones, with no app and no account
• The queue around the current song, with the requests of your guests marked
• Boosted songs and skip votes, when you allow them
• Karaoke mode: lyrics that follow the song, line by line

MUSIC QUIZ
• The shared screen of the Music Assistant music quiz
• Players join with a QR code
• Questions with a countdown, the reveal, and the scores after every round
• Every game type of the quiz, and a podium for the winners

HOME SCREEN
• Every player in your home with what it plays
• Open a player, the party or the quiz with one click of the remote
• Change server or sign out in the settings

SHOW A SCREEN FROM MUSIC ASSISTANT
• Send Now Playing, Party or Music Quiz to the Apple TV from Music Assistant on your phone or computer
• The TV gets temporary access to that one screen, so it works without signing in on the TV
• Your music keeps playing while the screen opens and closes

PRIVACY
The app talks to your own server and collects nothing about you. Your sign-in stays on the Apple TV.

REQUIREMENTS
• Music Assistant server 2.10 or newer
• Party and Music Quiz need their plugins on the server
• Apple TV HD or Apple TV 4K with tvOS 17 or newer

The app is in active development. Report a problem or ask for a feature at github.com/music-assistant/tvos.
```

### What's New

#### 1.0.0 — first release

```
The first release of Music Assistant for Apple TV.

• Now Playing for every player, with playback controls on the remote
• Search your music and play it, also with your voice
• Party: guests add songs with a QR code, with karaoke lyrics
• Music Quiz on the big screen
• Show any of these screens on the TV from Music Assistant

The app needs a Music Assistant server 2.10 or newer.
```

## Screenshots

The screenshots of the listing are in
[`app-screenshots-for-app-store/apple-tv`](app-screenshots-for-app-store/apple-tv), in the order
of the listing. The store takes 1920 × 1080 or 3840 × 2160 images.

A Debug build draws every screen with example data, so no server is needed. The script writes
3840 × 2160 PNG files in US English:

```sh
scripts/gallery-screenshots.sh --device <simulator udid> --out <folder> \
  home now-playing now-playing-picker party party-karaoke quiz-lobby
# The countdown, between two ticks.
scripts/gallery-screenshots.sh --device <simulator udid> --out <folder> --wait 4.5 quiz-answering
# The podium, after the confetti.
scripts/gallery-screenshots.sh --device <simulator udid> --out <folder> --wait 8 quiz-finished
```
