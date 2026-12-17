# Windows 7 to 8 upgrade stuck on a black screen ("Keep Windows settings, personal files and apps"): fix

## The symptom

You upgrade Windows 7 to Windows 8 by running `setup.exe` from inside Windows 7 and choosing **"Keep Windows settings, personal files and apps"**.

- Setup copies files and restarts.
- The Windows logo shows a percentage that climbs to 100%.
- The PC restarts again, shows the logo, then sits on a **black screen forever**. Waiting an hour changes nothing. No disk activity, no error.
- Forcing a restart may roll Setup back to Windows 7; otherwise you have to restore a backup.
- The same upgrade with **"Keep personal files only"** or **"Nothing"** works fine.

Changing hardware settings, drivers, CPU options or display adapters does not help.

## The cause

During the first boot after the upgrade, Windows 8 converts the LSA policy database (the security database that `lsass.exe` manages, stored in `HKLM\SECURITY\Policy`) to its new format. Part of the conversion rebuilds the Policy object's permission list (its DACL) by copying over the old list's entries.

The copy loop walks the old list using its **declared size** instead of its entry count. On the affected system the list declares **164 bytes**, but its 7 entries fill only **152**. The last 12 bytes are zeros. Windows 8 reads them as an entry of size zero, never moves past it, and `lsass.exe` loops forever. Nothing else can start, so the screen stays black.

Windows 7 itself never notices, because it only reads as many entries as the list says it has.

The fix is to set the declared size to the real size (164 → 152, hex `a4` → `98`) before upgrading. The extra bytes were unused, so nothing is lost.

## Who this affects

This is **not** a general Windows 7 → 8 problem. A clean install of Windows 7 has a correctly sized list, and most upgrades in 2012–13 went through fine.

It was found on a system whose security database dates back to **Windows 2000** and was carried through in-place upgrades to XP, Vista and 7. The flawed size was left by one of those older versions. Expect it on any Windows 7 that came from an upgrade chain starting at 2000 or XP, for example a "MS-DOS to Windows 10" upgrade-chain project. It is confirmed on one machine (a VirtualBox VM).

It's untested whether upgrading such a Windows 7 straight to Windows 10 hits the same hang.

## Fix with the script

The script checks first and changes nothing unless the list has exactly this flaw.

1. Take a backup or VM snapshot of Windows 7.
2. Create the folder `C:\LsaFix` and copy `LsaFix.cmd` and `LsaFix.ps1` into it.
3. Right-click `LsaFix.cmd` and choose **Run as administrator**.
4. Read the result:
   - **OK**: the sizes already match. Nothing to fix; your hang has another cause.
   - **NEEDS FIX**: answer **Y**. It backs up the key, fixes the size, exports it again to verify, and ends with **FIXED**.
   - **ERROR**: the list doesn't match the known flaw, and nothing was changed.
5. Run Windows 8 setup from inside Windows 7 and choose "Keep Windows settings, personal files and apps".

The registry key can only be read by the SYSTEM account, so `LsaFix.cmd` runs `LsaFix.ps1` as SYSTEM through a temporary scheduled task and deletes the task afterwards. It uses the PowerShell 2.0 built into Windows 7. Backups, the log and exported copies stay in `C:\LsaFix`; delete the folder once Windows 8 is installed.

Windows 8 converts the database during the upgrade, so Windows 8.1 and 10 upgrades afterwards don't need the fix again.

## Fix by hand

Open Command Prompt as administrator in Windows 7. Type each command on its own line.

1. Export the key as SYSTEM:

   ```
   schtasks /create /tn LsaExport /sc once /st 23:59 /ru SYSTEM /tr "reg export HKLM\SECURITY\Policy\SecDesc C:\sd.reg /y" /f
   schtasks /run /tn LsaExport
   ```

2. Open Notepad as administrator, then **File → Open**, set the type to **All Files**, and open `C:\sd.reg`. Don't double-click the file: that tries to import it as a normal user, which fails.
3. The first line of data ends `02,00,a4,\`. Change `a4` to `98` and save. If it ends with something else, stop: your list differs, and this edit doesn't apply.
4. Import it as SYSTEM:

   ```
   schtasks /create /tn LsaImport /sc once /st 23:59 /ru SYSTEM /tr "reg import C:\sd.reg" /f
   schtasks /run /tn LsaImport
   ```

5. Check: run `schtasks /run /tn LsaExport` again, then `type C:\sd.reg`. The first line should now end `02,00,98,\`.
6. Clean up:

   ```
   schtasks /delete /tn LsaExport /f
   schtasks /delete /tn LsaImport /f
   ```

## How it was found

The hung VM was paused and its memory dumped (`VBoxManage debugvm ... dumpvmcore`). Volatility 3 showed only `services.exe -setup` and `lsass.exe -setup` running. Stack traces with Microsoft's symbols put `lsass.exe` in `lsasrv.dll`'s LSA database upgrade ("Starting upgrade of LSA DB to revision ..."), inside a function that rebuilds the Policy DACL and calls `ntdll!RtlAddAce` over the old list's full declared size. The Windows 7 `SECURITY` hive, saved with `reg save`, showed the 164-byte list with 152 bytes of entries.
