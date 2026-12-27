# ECOWindows visual profiles 0.1
Portable, no service or persistent process. Tested by CI on a fixture, not on the user's real Windows session. The profile only changes RustyFiles 1.2.2's dock_performance and dock_magnify, with a journal and atomic backups. Game and CAD intentionally have the same conservative visual settings at this stage. The normal user's right sidebar, animations, and other preferences are not changed unless Apply is requested; Restore restores only the two recorded values and refuses conflicting edits. While active, close the settings UI before changing profile. The program may require a new sign-in for all changes to be applied. No registry, Defender, services, task priorities, or shell settings are changed.

Run in ordinary PowerShell:
```powershell
.\EcoProfile.ps1 -Action Plan
.\EcoProfile.ps1 -Action Apply -Profile Game
.\EcoProfile.ps1 -Action Status
.\EcoProfile.ps1 -Action Restore
```

Do not bypass script policy or antivirus. If the active profile conflicts with manual visual changes, inspect its *.ecowindows-profile.json and *.eco-backup-* files rather than overwriting settings. Backups and archived journals remain local. The lock file is intentionally retained. No automatic app detection is claimed. Measure identical CAD/game workloads before and after; reduced animation is not proof of improved FPS. Windows Search was previously observed stopped on the Dell; use RustyFiles's own name index rather than adding a second persistent indexer.
