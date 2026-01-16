# Disable OneDrive Auto Sync (PowerShell)
=====================================

A simple PowerShell script that stops OneDrive from automatically hijacking
your files and restores your Desktop, Documents, and Pictures folders back
to local storage.

This is especially useful for:
- Developers
- Modders
- Gamers
- Power users
- Anyone tired of OneDrive breaking builds or filling cloud storage


THE PROBLEM
-----------

On Windows 10 and Windows 11, OneDrive automatically backs up:
- Desktop
- Documents
- Pictures

This causes:
- Files being saved to OneDrive without consent
- Broken paths for scripts, mods, and builds
- Sync conflicts and file locks
- Slower performance and storage issues


WHAT THIS SCRIPT DOES
---------------------

- Stops OneDrive
- Disables OneDrive from starting on boot
- Restores Desktop, Documents, and Pictures to:
  C:\Users\YourName\
- Moves files out of OneDrive safely
- Does NOT delete any files


WHAT THIS SCRIPT DOES NOT DO
----------------------------

- Does NOT delete OneDrive from your system
- Does NOT remove your Microsoft account
- Does NOT touch unrelated files

(Full OneDrive removal can be added later if needed.)


REQUIREMENTS
------------

- Windows 10 or Windows 11
- PowerShell
- Administrator privileges


HOW TO USE
----------

1. Download or clone this repository
2. Right-click PowerShell
3. Choose "Run as Administrator"
4. Run the script:

   .\Disable-OneDrive.ps1

5. Restart your PC (recommended)


AFTER RUNNING
-------------

Your folders will now be located at:

C:\Users\YourName\Desktop
C:\Users\YourName\Documents
C:\Users\YourName\Pictures

Instead of:

C:\Users\YourName\OneDrive\Desktop
C:\Users\YourName\OneDrive\Documents
C:\Users\YourName\OneDrive\Pictures


SAFETY
------

- Non-destructive
- Fully reversible
- Uses official Windows registry paths
- No third-party tools


WHY THIS EXISTS
---------------

OneDrive is useful for some people, but forced folder redirection is not.

This script gives you control back.


LICENSE
-------

MIT License

Free to use, modify, and share.


CONTRIBUTING
------------

Pull requests and improvements are welcome.
Feel free to fork and adapt this into your own PC optimization tools.
