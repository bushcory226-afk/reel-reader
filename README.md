# Reel Reader

Paste an Instagram reel link, get one folder with everything Claude needs to "watch" it:

- **transcript.txt**: what is said in the reel, with times (made on your Mac by free Whisper)
- **onscreen-text.txt**: the words shown on screen
- **caption.txt**: the post's caption
- **storyboard.jpg**: 8 still frames in one picture
- **frames/**: the single frames
- **FOR-CLAUDE.txt**: all of the above in one file

Everything is free and runs on your Mac. No accounts, no subscriptions.

If you have Google Drive for desktop on your Mac, reels save to **My Drive / Reels**, so you can just tell Claude "check my latest reel." Otherwise they save to **Desktop / Reels**.

## Setup (one time, about 15 minutes)

Do one step, wait for it to finish, then do the next.

1. Open **Terminal**: press Command + Space, type `Terminal`, press Return.
2. Check for Homebrew. Paste this and press Return:
   ```
   brew --version
   ```
   If it shows a version number, skip to step 4.
3. Install Homebrew (the free Mac app installer). Paste this, press Return, and follow what it says:
   ```
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   ```
4. Install the four free tools:
   ```
   brew install yt-dlp ffmpeg whisper-cpp tesseract
   ```
5. Download `reel.sh` from this page into your **Downloads** folder (open the file, then click the download button).
6. Set up the `reel` command (also downloads the free speech model, about 150 MB):
   ```
   bash ~/Downloads/reel.sh --install
   ```
7. Close Terminal and open it again.

## Use it

Type `reel`, a space, paste the link, press Return:
```
reel https://www.instagram.com/reel/XXXXXXXX/
```

If Instagram wants a sign-in, the tool tries your Chrome sign-in. Your Mac may ask for your password so it can read Chrome; type it and click Allow.

If the link still won't download, save or screen record the reel, then type `reel ` and drag the video file into the Terminal window.

To see what's installed: `reel --check`

## Notes

- **Personal use only.** Use it on reels you're allowed to view, respect Instagram's terms and creators' rights, and don't re-post other people's videos.
- Better transcripts (slower): `REEL_MODEL=ggml-small.en.bin reel --install`, then run reels with `REEL_MODEL=ggml-small.en.bin reel <link>`.
- Use a different Chrome profile: `REEL_BROWSER="chrome:Profile 1" reel <link>`.
