# KOGG LINK for Windows

[Get the latest Windows x64 installer](https://kogg-link.pages.dev/download) · [Website](https://kogg-link.pages.dev/) · [Release notes and SHA-256 hashes](https://github.com/ukeme02/kogg-link-downloads/releases)

This repository distributes Windows builds and checks the published installer. KOGG LINK runs in its own window with a local dashboard and floating speed widgets. Windows 10 or 11 x64 and Microsoft Edge WebView2 are required.

Device-wide bonding is in beta. It requires Windows 10 version 2004 or later, administrator access, Ethernet and Wi-Fi, and a dedicated Linux relay you control. The installer includes the relay setup guide and tools. No hosted relay is included.

For a manual installation, check the SHA-256 hash against the release notes and exit KOGG LINK from the system tray first. The current MSI has no Windows publisher signature.

From 0.7.0 onward, choose **Check for updates** in the app or tray menu and approve the update. KOGG LINK checks the signed release details and the downloaded MSI before installing, then reopens automatically. If you use 0.6.0 or earlier, install the latest MSI manually once.
