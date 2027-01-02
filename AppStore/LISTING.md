# App Store version: what to do and what to paste

The name, app ID, version and privacy link are in `Config.xcconfig`. Change them only there.
The name is **Clipurr**. The app ID can't change after the first upload.

## Before submitting

1. Put the privacy policy below online, at the address in `Config.xcconfig`, and a support page with a way to reach you.
2. In App Store Connect → Business: accept the Paid Apps agreement and fill in bank and tax details. In-app purchases don't load, not even in TestFlight, until it's active.
3. Apps → + → New App → macOS, name Clipurr, app ID `com.nurulhasan.clipurr`, SKU `clipurr-mac`.
4. Pricing: **Free**. The one payment is an in-app purchase.
5. In-App Purchases → + → **Non-Consumable**, twice:

| Reference name | Product ID | Price | Display name | Description |
|---|---|---|---|---|
| 7-day Trial | `com.nurulhasan.clipurr.trial` | $0.00 | 7-day Trial | Everything in Clipurr, free for 7 days |
| Pay Once | `com.nurulhasan.clipurr.unlock` | $1.99, India ₹99 | Clipurr, Pay Once | Keep Clipurr for good. One payment. |

   Each needs a review screenshot: the last guide page for the trial, the payment card for the other.
6. The build is ready in `build/Clipurr-b4.xcarchive (packed as .tgz)`. To make a new one, open `AppStore.xcodeproj` in Xcode: Product → Archive → Distribute App → App Store Connect → Upload.
7. Test in TestFlight. Payments there are free and not real.
8. On the version page, add the texts and pictures, **select both in-app purchases**, and submit. The first purchases have to go in with a version.

For every later upload, raise `CURRENT_PROJECT_VERSION` by one.

## Payment without a login

The download is free. "Start Free Trial" gets the $0 trial, and after 7 days "Pay Once" unlocks Clipurr for good. Both go through the App Store with the Apple Account already on the Mac. Clipurr has no login and no server, and never learns who bought it. "Restore Purchase" brings a payment back on another Mac.

Don't write "no Apple ID needed" anywhere: the App Store itself needs one.

After day 7 nothing is saved and the clips are locked, but they're kept, and a backup can still be made.

## Pictures

`Pictures/` has five at 2880 × 1800, in the order to upload them. They don't mention price, because Apple doesn't want prices in pictures.

## If App Review rejects the pasting

Apple approved another clipboard app (Clipbara) that pastes the same way: optional, and only sending ⌘V. Apps that used the Accessibility API for it were rejected under guideline 2.4.5.

1. Reply in App Store Connect with the reviewer notes below and ask for the exact problem. You can also appeal.
2. If they still say no, empty `PASTE_IN_APPS` in `Config.xcconfig`, raise the build number and upload again. Picking a clip then only copies it, and the permission page is gone.
   Also remove the pasting lines from the description and the reviewer notes.

## Listing

**Subtitle:** Clipboard history with a cat

**Keywords:** copy,paste,manager,screenshot,snippets,pin,productivity,menu bar,text,ocr,private,offline,backup

**Category:** Productivity. **Age rating:** 4+ (answer No to everything).

**Description:**

Everything you copy, kept in one place and easy to find again.

Press ⌘⇧V in any app to see your recent text, links, images and files. Pick one, then press ⌘V. Or let Clipurr paste it for you.

- Newest first, with search and tabs for text, links, images and files
- Search the words inside screenshots and pictures, and copy them
- Pin the clips you use often
- Add new screenshots automatically, and keep them together in Pictures or a folder you choose
- Lock your clips with Touch ID or your Mac's password
- Private mode: pause saving for 15 minutes, an hour or as long as you like
- Move your history to a new Mac with a backup file, no cloud needed
- Light and dark looks, and a cat that naps on top

Private, because it's offline. Clipurr has no permission to use the internet, so macOS blocks every connection. Your history stays on your Mac.

Free for 7 days with everything included, then one payment to keep it. No subscription, no account to create, no ads. If you don't pay, nothing is charged: saving stops and your clips are locked, and you can still back them up.

**App privacy answers:** Data not collected.

**Notes for the reviewer:**

Clipurr is a menu bar app with no Dock icon. The setup guide opens on first launch. Afterwards, copy some text and press Command-Shift-V to open the history. Click a clip, then press Command-V in any app. No sign-in is needed.

PURCHASES: the download is free. The last step of the guide starts a 7-day trial, a $0 non-consumable called "7-day Trial". It says how long the trial lasts, what stops working afterwards and what the full version costs. Then "Clipurr, Pay Once", a non-consumable, unlocks the app for good. To see the payment screen without waiting: Settings > General > Pay Once. Restore Purchase is on that screen and in the guide.

PASTING is optional. In the guide, or in Settings, the user chooses "Paste for me" or "I'll press Command-V". Only with the first does the app ask for permission, and it then sends one Command-V to the app in front, only after the user picks a clip. It uses CGPreflightPostEventAccess, CGRequestPostEventAccess and CGEvent, which are available in the App Sandbox. It doesn't use the Accessibility API and can't read the screen, other apps or keystrokes. Everything else works without it.

SCREENSHOTS: the app makes the folder Pictures > Clipurr and adds new screenshots saved there to the history. That's what the Pictures folder entitlement is for. The user can also choose the folder their Mac saves screenshots in, usually Desktop; new ones then move to Pictures > Clipurr, unless the user picks another folder or "Don't move". Words in pictures are found on the Mac with Apple's Vision framework.

The app has no network entitlement. Opening at login is off unless the user turns it on.

## Privacy policy

**Last updated:** 2 January 2027

Clipurr keeps a history of what you copy so you can use it again.

- **What it saves:** text, links, images and references to files you copy, and the name of the app you copied from. If you choose a screenshots folder, it also saves references to new screenshots there, and moves them to another folder if you ask it to.
- **Words in pictures:** your Mac finds the words in copied pictures and screenshots so you can search them. You can turn this off.
- **Where:** only on your Mac, in the app's private folder. The app never connects to the internet. A backup file is saved only when you make one, where you choose. It isn't encrypted, so keep it somewhere safe.
- **Pasting:** if you allow it, the app presses ⌘V for you when you pick a clip. It can't see what you type or what's in other apps.
- **Touch ID:** macOS checks it and tells the app only yes or no.
- **Payment:** the App Store handles it. We don't receive your name, email or card details.
- **What we collect:** nothing. There are no accounts, analytics or ads, and nothing is shared with anyone.
- **Your control:** you can delete single clips, clear the history, set old clips to delete automatically, pause saving, or leave out apps. Content that an app marks as private, such as a password, is not saved.
- **Contact:** [your support email]
