# KOGG LINK for Windows

[Get the latest Windows x64 installer](https://kogg-link.pages.dev/download) · [Website](https://kogg-link.pages.dev/) · [Release notes and SHA-256 hashes](https://github.com/ukeme02/kogg-link-downloads/releases)

This repository distributes Windows builds and checks the published installer. KOGG LINK runs in its own window with a local dashboard and floating speed widgets. Windows 10 or 11 x64 and Microsoft Edge WebView2 are required.

**Share browsing** uses Ethernet and Wi-Fi for separate HTTPS connections in a new Chrome or Edge window. It needs no server and leaves other apps on their usual connection.

Version 0.9.0 prepares the Windows app for managed bonding. **The hosted relay service is not online yet.** Device-wide bonding remains in beta and requires a dedicated Linux relay you control, Windows 10 version 2004 or later, administrator access, Ethernet and Wi-Fi. The app includes a private relay setup wizard. Hosting and data charges may apply.

For a manual installation, check the SHA-256 hash against the release notes and exit KOGG LINK from the system tray first. The current MSI has no Windows publisher signature.

From 0.7.0 onward, choose **Check for updates** in the app or tray menu and approve the update. KOGG LINK checks the signed release details and the downloaded MSI before installing, then reopens automatically. If you use 0.6.0 or earlier, install the latest MSI manually once.
