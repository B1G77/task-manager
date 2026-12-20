import Foundation

/// Plain-language descriptions for common macOS processes that have no manual
/// page, or whose manual page is too terse to help. Matched on the exact
/// process (executable) name. Everything else falls back to the manual pages,
/// the owning app or the install location.
enum KnownProcesses {
    static func description(for name: String) -> String? {
        table[name]
    }

    private static let table: [String: String] = [
        // Core system
        "kernel_task": "The macOS kernel. It manages memory, the processors and hardware. High CPU here often means macOS is cooling the Mac down by keeping the processor busy.",
        "launchd": "The first process macOS starts. It starts, stops and restarts every other background service.",
        "WindowServer": "Draws everything you see on screen: windows, the menu bar, the Dock and animations. It uses more CPU with more displays, transparency and moving content.",
        "loginwindow": "Manages your login session: the login screen, the lock screen and logging out.",
        "logd": "Collects log messages from apps and the system (the unified log).",
        "UserEventAgent": "Runs small system plug-ins that react to events such as network changes or devices being connected.",
        "cfprefsd": "Reads and writes the settings (preferences) of apps and macOS.",
        "distnoted": "Delivers notifications between processes, for example when a setting changes.",
        "syslogd": "Receives and stores older-style system log messages.",
        "notifyd": "Passes short system notifications between processes.",
        "powerd": "Manages power: sleep, wake, battery and energy settings.",
        "thermalmonitord": "Watches the Mac's temperature and slows the processor if it gets too hot.",
        "coreaudiod": "The audio system. Every app that plays or records sound goes through it.",
        "coreservicesd": "Keeps track of installed apps and which app opens which file type.",
        "lsd": "Launch Services: knows which apps are installed and which app opens which file.",
        "runningboardd": "Decides which apps and background tasks may run, and how much memory and CPU they get.",
        "kernelmanagerd": "Loads and manages kernel and system extensions.",
        "sysmond": "Collects process statistics for tools such as Activity Monitor and this Task Manager.",
        "taskgated": "Checks whether a process may inspect or control another process.",
        "opendirectoryd": "Manages user accounts, groups and passwords.",
        "securityd": "Manages keychains, certificates and passwords.",
        "trustd": "Checks certificates, for example for secure websites and signed apps.",
        "syspolicyd": "Gatekeeper: checks that apps you open are signed and safe.",
        "XprotectService": "XProtect: Apple's built-in malware scanner.",
        "endpointsecurityd": "Lets approved security apps monitor the system.",
        "tccd": "Manages privacy permissions (camera, microphone, files, screen recording).",
        "amfid": "Checks app code signatures before code runs.",
        // Desktop
        "Dock": "The Dock, Launchpad, Mission Control and desktop wallpaper.",
        "Finder": "The Finder: files, folders and the desktop icons.",
        "SystemUIServer": "Draws some menu bar items, such as older menu extras.",
        "ControlCenter": "Control Center and many menu bar icons (Wi-Fi, Bluetooth, sound, battery).",
        "NotificationCenter": "Notification Center and the banners that appear in the corner of the screen.",
        "WallpaperAgent": "Draws and changes the desktop wallpaper.",
        "Spotlight": "The Spotlight search window.",
        "TextInputMenuAgent": "The keyboard input menu in the menu bar.",
        "universalaccessd": "Accessibility features such as zoom and VoiceOver support.",
        "AirPlayUIAgent": "Shows AirPlay and screen mirroring controls.",
        "WindowManager": "Stage Manager and window tiling.",
        "talagent": "Restores app windows after a restart and keeps apps in memory for fast switching.",
        // Search and indexing
        "mds": "Spotlight's metadata server. It keeps the search index up to date.",
        "mds_stores": "Spotlight's index storage. High CPU usually means it is indexing new or changed files.",
        "mdworker": "A Spotlight worker that reads files to index them.",
        "mdworker_shared": "A Spotlight worker that reads files to index them.",
        "corespotlightd": "Indexes content that apps give to Spotlight (mails, notes, messages).",
        "photoanalysisd": "Analyses your photos for faces, objects and Memories. It works mostly when the Mac is idle.",
        "mediaanalysisd": "Analyses photos and videos (text in images, objects, scenes).",
        // Network and cloud
        "mDNSResponder": "Bonjour and DNS: finds devices on your network and looks up website addresses.",
        "configd": "Manages network configuration (Wi-Fi, Ethernet, VPN).",
        "airportd": "Manages the Wi-Fi hardware.",
        "WiFiAgent": "The Wi-Fi menu and Wi-Fi notifications.",
        "bluetoothd": "Manages Bluetooth devices.",
        "BTLEServerAgent": "Handles Bluetooth Low Energy accessories and nearby Apple devices.",
        "sharingd": "AirDrop, Handoff, Universal Clipboard and other sharing features.",
        "rapportd": "Lets your Apple devices find and talk to each other (Continuity).",
        "nsurlsessiond": "Downloads and uploads in the background for apps and macOS.",
        "cloudd": "iCloud sync engine.",
        "bird": "iCloud Drive: syncs files between this Mac and iCloud.",
        "fileproviderd": "Connects cloud storage apps (iCloud Drive, Dropbox, Google Drive) to the Finder.",
        "apsd": "Apple Push Notification service: receives notifications from Apple's servers.",
        "identityservicesd": "iMessage and FaceTime account services.",
        "akd": "Apple Account sign-in and authentication.",
        "networkserviceproxy": "Network privacy features such as iCloud Private Relay.",
        "symptomsd": "Watches network quality to help macOS choose the best connection.",
        // Updates, backup, storage
        "softwareupdated": "Checks for and installs macOS updates.",
        "backupd": "Time Machine backups.",
        "diskarbitrationd": "Mounts and ejects disks and USB drives.",
        "fseventsd": "Tracks file changes so apps such as Spotlight and Time Machine know what changed.",
        "deleted": "Frees disk space by removing purgeable files when storage gets low.",
        "kextd": "Loads kernel extensions (drivers).",
        // Media and devices
        "appleh16camerad": "The camera service for the built-in camera.",
        "VDCAssistant": "The camera service for the built-in or a connected camera.",
        "corebrightnessd": "Adjusts screen brightness and Night Shift.",
        "AMPDevicesAgent": "Connects iPhone and iPad to the Finder for syncing and backups.",
        "ReportCrash": "Writes a crash report when an app crashes.",
        "screencaptureui": "The screenshot and screen recording tool.",
        "siriactionsd": "Runs Siri and Shortcuts actions.",
        "assistantd": "Siri.",
        // Apps' shared helpers
        "com.apple.WebKit.WebContent": "A Safari (or other web view) tab. Each open web page runs in its own process.",
        "com.apple.WebKit.Networking": "Network loading for Safari and other apps that show web pages.",
        "com.apple.WebKit.GPU": "Graphics work for Safari and other apps that show web pages.",
        "QuickLookUIService": "Quick Look previews (press Space on a file).",
        "CursorUIViewService": "Shows the text cursor and dictation indicator.",
        "Electron": "An app built with Electron (a web-based app framework).",
    ]
}
