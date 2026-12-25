/// What macOS's own programs do, why they get busy, and what helps. Written for someone who found the
/// name in Activity Monitor and wonders whether it's a virus.
struct Explanation {
    let what: String
    let busy: String
    let help: String
}

enum Explanations {
    static func of(_ program: String) -> Explanation? {
        if let e = table[program] { return e }
        // "mdworker_shared", "com.apple.WebKit.WebContent.Development" and the like.
        return table.filter { program.hasPrefix($0.key) && $0.key.count > 4 }.max { $0.key.count < $1.key.count }?.value
    }

    static var names: [String] { table.keys.sorted { $0.lowercased() < $1.lowercased() } }

    private static let wait = "Nothing to do. It finishes by itself; keep the Mac plugged in and awake."

    private static let table: [String: Explanation] = [
        "kernel_task": .init(what: "The core of macOS: memory, disks, network and heat.", busy: "When the Mac is hot, it takes up processor time on purpose so other programs slow down and the Mac cools.",
                             help: "Let the Mac cool: move it off cushions, clear the vents, unplug accessories you aren't using. You can't quit it."),
        "WindowServer": .init(what: "Draws everything you see on every screen.", busy: "Many windows, several or high-resolution screens, moving video, or an app that redraws all the time.",
                              help: "Close windows you don't need, or quit the app that keeps moving. Reduce Transparency in Accessibility settings also helps."),
        "launchd": .init(what: "The first program to start. It starts and restarts all the others.", busy: "Something keeps crashing and being started again.", help: "Restart the Mac. If it comes back, look for an app you installed recently."),
        "mds": .init(what: "Spotlight, which keeps the index that search uses.", busy: "Many files changed: after a macOS update, a big copy, or plugging in a disk.", help: wait),
        "mds_stores": .init(what: "Spotlight, saving its search index to the disk.", busy: "Many files changed: after a macOS update, a big copy, or plugging in a disk.",
                            help: "It finishes by itself, usually within a few hours. To skip a folder, add it to Search Privacy in Spotlight settings."),
        "mdworker": .init(what: "Spotlight, reading files so search can find what's in them.", busy: "New or changed files are waiting to be read.", help: wait),
        "corespotlightd": .init(what: "Spotlight, for things inside apps: mail, notes, messages.", busy: "An app added or changed many items.", help: wait),
        "spotlightknowledged": .init(what: "Spotlight, learning which results matter to you.", busy: "It works through new items, mostly after an update.", help: wait),
        "photoanalysisd": .init(what: "Photos, recognizing people, pets, places and things in your pictures.", busy: "New pictures arrived, or macOS was updated. It works while Photos is closed.",
                                help: "Leave the Mac plugged in overnight. A large library can take several nights."),
        "photolibraryd": .init(what: "Looks after your Photos library.", busy: "Pictures are being added or synced with iCloud.", help: wait),
        "mediaanalysisd": .init(what: "Looks through photos and videos for text, faces and scenes, for Live Text and search.", busy: "New pictures or videos arrived, or macOS was updated.", help: wait),
        "cloudphotod": .init(what: "Syncs Photos with iCloud.", busy: "Pictures are being uploaded or downloaded.", help: "It ends when the sync does. Photos shows how many items are left."),
        "bird": .init(what: "Syncs iCloud Drive.", busy: "Files in iCloud Drive changed, often many small ones.", help: "Let it finish. If it runs for days, move folders with thousands of files (like code projects) out of iCloud Drive."),
        "cloudd": .init(what: "Moves data to and from iCloud for your apps.", busy: "Something is syncing.", help: wait),
        "fileproviderd": .init(what: "Connects Finder to iCloud Drive, Dropbox, Google Drive and OneDrive.", busy: "One of those services is syncing many files.", help: "Look at that service's own menu for progress. Pausing its sync shows whether it's the cause."),
        "nsurlsessiond": .init(what: "Downloads and uploads in the background, for macOS and your apps.", busy: "A large download, often a macOS or app update or iCloud.", help: "Look in Software Update and the App Store for downloads under way."),
        "softwareupdated": .init(what: "Looks for macOS updates and downloads them.", busy: "An update is being checked, downloaded or prepared.", help: "Open Software Update to see it, and let it finish."),
        "installd": .init(what: "Installs apps and updates.", busy: "Something is being installed.", help: wait),
        "appstoreagent": .init(what: "The App Store, in the background.", busy: "Apps are being updated or checked.", help: "Open the App Store's Updates page to see what's going on."),
        "backupd": .init(what: "Time Machine.", busy: "A backup is running. The first one, or one after a big change, takes longest.", help: "Let it finish, or stop it from the Time Machine menu."),
        "XProtect": .init(what: "Apple's built-in scanner for harmful software.", busy: "It scans at quiet moments and after its list of known threats is updated.", help: wait),
        "XprotectService": .init(what: "Apple's check for harmful software when an app opens.", busy: "A new or updated app is being checked.", help: wait),
        "syspolicyd": .init(what: "Checks that apps are signed and safe before they open.", busy: "Many new programs are being started, common while developing or updating.", help: wait),
        "trustd": .init(what: "Checks certificates, so secure websites and apps can be trusted.", busy: "Many secure connections, or a certificate that can't be checked.", help: "If it goes on for hours, restart the Mac."),
        "tccd": .init(what: "Remembers which apps may use your camera, microphone, files and so on.", busy: "An app keeps asking for permission.", help: "Look in Privacy & Security settings for an app you've just installed."),
        "secd": .init(what: "Looks after your passwords and iCloud Keychain.", busy: "Passwords are syncing between your devices.", help: wait),
        "accountsd": .init(what: "Keeps you signed in to iCloud, mail and other accounts.", busy: "An account can't sign in, so it keeps trying.", help: "Open Internet Accounts and iCloud settings, and sign in again where asked."),
        "akd": .init(what: "Signs you in with your Apple Account.", busy: "It keeps trying to sign in.", help: "Open your Apple Account in System Settings and sign in again if asked."),
        "identityservicesd": .init(what: "Connects your Apple devices for iMessage, FaceTime and Handoff.", busy: "It's signing in or syncing messages.", help: "If it lasts, sign out of Messages and in again."),
        "imagent": .init(what: "iMessage, in the background.", busy: "Messages are syncing.", help: wait),
        "rapportd": .init(what: "Lets your Apple devices find each other, for Handoff, AirDrop and unlocking with your watch.", busy: "Devices nearby come and go.", help: "It's part of macOS and safe to allow when the firewall asks. Turning off Handoff keeps it quieter."),
        "sharingd": .init(what: "AirDrop, Handoff, shared clipboard and Instant Hotspot.", busy: "A file is being shared, or devices nearby come and go.", help: "Turn off AirDrop for a moment to see whether it calms down."),
        "bluetoothd": .init(what: "Bluetooth.", busy: "A device keeps connecting and disconnecting.", help: "Turn Bluetooth off and on, or remove a device that no longer works."),
        "airportd": .init(what: "Wi-Fi.", busy: "The signal is weak, or it's looking for networks.", help: "Move closer to the router, or forget networks you no longer use."),
        "mDNSResponder": .init(what: "Finds websites, printers and devices by name.", busy: "Many lookups, or a network that answers badly.", help: "Reconnect to the network, or restart the router."),
        "coreaudiod": .init(what: "Sound: every app's audio goes through it.", busy: "Audio is playing or being recorded, or a sound effect or virtual sound device is active.", help: "Quit apps that use sound one by one. If sound is broken, restart the Mac."),
        "VTDecoderXPCService": .init(what: "Plays video.", busy: "A video is playing, sometimes in a browser tab you can't see.", help: "Close tabs and windows with video."),
        "VTEncoderXPCService": .init(what: "Compresses video, for recording, calls and screen sharing.", busy: "You're recording, sharing the screen or on a video call.", help: "It ends when the recording or call does."),
        "replayd": .init(what: "Screen recording and sharing.", busy: "An app is recording or watching the screen.", help: "Look for the recording mark in the menu bar and stop it there."),
        "distnoted": .init(what: "Passes messages between apps.", busy: "One app is sending far too many.", help: "Quit apps one by one to find which. Restarting the Mac clears it."),
        "cfprefsd": .init(what: "Saves every app's settings.", busy: "An app keeps saving its settings.", help: "Quit apps you opened recently. It's safe and restarts by itself."),
        "sharedfilelistd": .init(what: "Keeps lists of recent files and Finder favorites.", busy: "An app keeps changing a list.", help: "Restart the Mac."),
        "lsd": .init(what: "Knows which app opens which kind of file.", busy: "Apps were installed, updated or removed.", help: wait),
        "logd": .init(what: "Writes down what the system does, for finding problems.", busy: "Something is writing far too many messages.", help: "Restart the Mac. If it returns, suspect an app you installed recently."),
        "spindump": .init(what: "Makes a report when an app stops responding.", busy: "An app froze.", help: "Find the frozen app and quit it."),
        "ReportCrash": .init(what: "Makes a report when an app crashes.", busy: "Something crashes again and again.", help: "Look in Console under Crash Reports for the name that repeats."),
        "analyticsd": .init(what: "Collects usage reports for Apple.", busy: "It's preparing a report.", help: "You can turn it off in Privacy & Security, under Analytics & Improvements."),
        "triald": .init(what: "Downloads small updates to Siri and other smart features.", busy: "An update is being fetched.", help: wait),
        "suggestd": .init(what: "Finds contacts, events and suggestions in your mail and messages.", busy: "New mail or messages are being read, on this Mac only.", help: wait),
        "duetexpertd": .init(what: "Learns which apps and files to suggest.", busy: "It updates what it has learned.", help: wait),
        "knowledgeconstructiond": .init(what: "Builds on-device knowledge for Siri and search.", busy: "New content is being processed, mostly after an update.", help: wait),
        "intelligenceplatformd": .init(what: "Prepares on-device information for Apple's smart features.", busy: "New content is being processed, mostly after an update.", help: wait),
        "corespeechd": .init(what: "Listens for “Siri”.", busy: "Siri or Dictation is in use.", help: "You can turn off listening for Siri in Siri settings."),
        "assistantd": .init(what: "Siri.", busy: "Siri is working or syncing.", help: wait),
        "contactsd": .init(what: "Your contacts.", busy: "Contacts are syncing, or an account keeps failing.", help: "Open Contacts and look for an account that asks you to sign in."),
        "calaccessd": .init(what: "Your calendars.", busy: "Calendars are syncing, or an account keeps failing.", help: "Open Calendar and look for a warning sign next to an account."),
        "remindd": .init(what: "Reminders.", busy: "Reminders are syncing.", help: wait),
        "mobileassetd": .init(what: "Downloads extra parts of macOS: voices, dictionaries, fonts, wallpapers.", busy: "Something is being downloaded.", help: wait),
        "quicklookd": .init(what: "Makes file previews in Finder.", busy: "A folder with many or very large files is open.", help: "Close that Finder window."),
        "QuickLookUIService": .init(what: "Shows file previews in Finder.", busy: "A large file is being previewed.", help: "Close the preview."),
        "revisiond": .init(what: "Keeps earlier versions of your documents.", busy: "A large document is saved often.", help: wait),
        "fseventsd": .init(what: "Notes which files change, for backups and search.", busy: "Very many files are changing.", help: "Look for a copy, a sync or a build under way."),
        "deleted": .init(what: "Frees disk space by clearing what can be cleared.", busy: "The disk is nearly full.", help: "Empty the Trash and make room."),
        "loginwindow": .init(what: "Signs you in and keeps your session running.", busy: "It rarely is, except when you sign in or out.", help: "Restart the Mac if it stays busy."),
        "Dock": .init(what: "The Dock, Mission Control and the desktop picture.", busy: "A moving wallpaper, or many windows in Mission Control.", help: "Choose a still wallpaper."),
        "Finder": .init(what: "Finder: your files and the desktop.", busy: "It's copying, or measuring folder sizes.", help: "Close windows on slow disks and turn off Calculate All Sizes in View Options."),
        "ControlCenter": .init(what: "Control Center and the menu-bar icons.", busy: "It rarely is.", help: "Restart the Mac if it stays busy."),
        "NotificationCenter": .init(what: "Notifications and widgets.", busy: "A widget keeps updating.", help: "Remove widgets you added recently."),
        "WallpaperAgent": .init(what: "Shows your wallpaper.", busy: "A moving wallpaper or screen saver is playing.", help: "Choose a still picture in Wallpaper settings."),
        "locationd": .init(what: "Works out where the Mac is.", busy: "An app keeps asking for your location.", help: "Look in Privacy & Security, Location Services, for who asked recently."),
        "com.apple.WebKit.WebContent": .init(what: "One open web page, in Safari or inside another app.", busy: "The page runs animations, video or heavy scripts.", help: "Close tabs you don't need, starting with ones that play or move."),
        "com.apple.WebKit.Networking": .init(what: "Loads web pages for Safari and other apps.", busy: "Pages are loading or downloading.", help: wait),
        "com.apple.WebKit.GPU": .init(what: "Draws web pages for Safari and other apps.", busy: "A page has video, animation or 3D.", help: "Close tabs that move."),
        "com.apple.Virtualization.VirtualMachine": .init(what: "A virtual machine, often Docker, OrbStack or a Linux tool.", busy: "Something is running inside it.", help: "Stop the containers or the machine in that app."),
        "ANECompilerService": .init(what: "Prepares on-device AI models for the Mac's Neural Engine.", busy: "An app loaded a new model.", help: wait),
        "hidd": .init(what: "Keyboard, mouse and trackpad.", busy: "Fast mouse movement, or a faulty device.", help: "Unplug mice, keyboards and adapters one by one."),
        "opendirectoryd": .init(what: "Knows the Mac's users and groups.", busy: "A network account server isn't answering.", help: "Restart the Mac. At work, ask your IT team."),
        "powerd": .init(what: "Battery, sleep and power.", busy: "It rarely is.", help: "Restart the Mac if it stays busy."),
        "PerfPowerServices": .init(what: "Keeps the battery and energy history that System Settings shows.", busy: "It's summing up a day's records.", help: wait),
        "runningboardd": .init(what: "Keeps track of which apps are running and what they may do in the background.", busy: "Apps start and stop often.", help: wait),
        "dasd": .init(what: "Decides when background work may run.", busy: "Much work is waiting, usually after an update.", help: wait),
    ]
}
