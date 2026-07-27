# Remove OneDrive and Edge for Windows

**Windows Declutter** - a modern GUI to wipe OneDrive and uninstall Microsoft Edge on Windows 10/11.

- **Wipe OneDrive** - restore Desktop, Documents, Pictures locally, uninstall OneDrive, delete leftover OneDrive files
- **Remove Microsoft Edge** - uninstall the browser and block Edge Update from bringing it back
- Run **one** of them, or **both**

![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-0078D4?logo=windows&logoColor=white)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1+-5391FE?logo=powershell&logoColor=white)

---

## Quick start

1. Download / clone this repo
2. Double-click **`Run-Declutter.bat`** (asks for Administrator)
3. Tick what you want → **Run selected**
4. Reboot when finished

Or from an elevated PowerShell:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
.\WindowsDeclutter.ps1
```

---

## What each option does

### Wipe OneDrive

- Stops OneDrive processes and uninstalls the app
- Recovers Desktop / Documents / Pictures / Music / Videos / Downloads into `%USERPROFILE%\…` first
- Then **permanently deletes** every OneDrive folder and leftover data on the PC
- Blocks file sync / Known Folder Move via policy
- Hides OneDrive from Explorer and removes scheduled tasks
- Restarts Explorer so local paths apply

Your personal Desktop/Documents/Pictures content is moved local first — the OneDrive cloud folder itself is wiped.

### Remove Microsoft Edge

- Force-uninstalls Edge via its own `setup.exe`
- Disables Edge Update services & scheduled tasks
- Removes desktop / Start / taskbar shortcuts
- Policy-blocks Edge from being reinstalled
- Cleans leftover Edge folders when possible

**Keeps WebView2** — many apps depend on it.

> On some Windows 11 builds Microsoft re-provisions Edge after major feature updates. Re-run this tool if it comes back.

---

## Requirements

- Windows 10 or Windows 11
- Administrator privileges
- PowerShell 5.1+

---

## Files

| File | Purpose |
|------|---------|
| `Run-Declutter.bat` | Double-click launcher (elevates) |
| `WindowsDeclutter.ps1` | Modern GUI + cleanup logic |
| `Disable-OneDrive.ps1` | Legacy alias → opens the GUI |

---

## Safety

- OneDrive path: non-destructive file moves; registry uses official shell-folder keys
- Edge path: uses Microsoft’s uninstall flags; WebView2 left alone
- Always review the activity log in the GUI before rebooting

---

## License

MIT — free to use, modify, and share.
