# Windows 7 to 8 upgrade stuck on a black screen ("Keep Windows settings, personal files and apps"): fix

Your Windows 7 → Windows 8 in-place upgrade reaches 100%, restarts, and then sits on a black screen forever. The same upgrade works when you choose "Keep personal files only". If that matches, this page is probably about your problem. It explains the cause and shows how to check for it in a minute. It also gives a script and a manual method to fix it before you run Windows 8 setup again.

**New here because you're doing an MS-DOS-to-Windows-10 upgrade chain?** The whole tested route, stage by stage, is in [CHAIN.md](CHAIN.md).

**Contents**

- [The symptom in detail](#the-symptom-in-detail)
- [Quick check: is this your problem?](#quick-check-is-this-your-problem)
- [Who this affects](#who-this-affects)
- [The cause, step by step](#the-cause-step-by-step)
- [Fix with the script](#fix-with-the-script)
- [Fix by hand](#fix-by-hand)
- [Undoing the fix](#undoing-the-fix)
- [Things that do not help](#things-that-do-not-help)
- [How the cause was found](#how-the-cause-was-found)
- [Questions](#questions)
- [The full upgrade chain](CHAIN.md)
- [Files in this repository](#files-in-this-repository)

---

## The symptom in detail

You run `setup.exe` from the Windows 8 disc or ISO **from inside Windows 7**. That makes it an in-place upgrade, not a clean install. You choose **"Keep Windows settings, personal files and apps"**, and this is what happens:

1. Setup checks compatibility, copies files and restarts. So far everything looks normal.
2. The Windows 8 logo appears with a percentage underneath ("Getting devices ready" and similar). It climbs all the way to **100%**.
3. The PC restarts a second time.
4. The Windows logo shows briefly, then the screen goes **black**. Sometimes there's a short burst of disk activity first, which then stops.
5. **Nothing else ever happens.** There are no spinning dots, no error and no further restarts. Waiting 45 minutes or more changes nothing.
6. Forcing a restart may make Setup roll back to Windows 7. Otherwise you have to restore a backup or snapshot.

Two details pin it down:

- The **same Windows 8 media on the same PC** works with **"Keep personal files only"** or **"Nothing"**. Those options build a fresh Windows 8 and only copy your files across, so they never convert the old security database.
- Setup's logs don't explain it. They are `C:\$WINDOWS.~BT\Sources\Panther\setupact.log` and `setuperr.log`. Any warnings in them are unrelated, such as the Windows Media DRM migration plug-in failing with `0x80070057`.

## Quick check: is this your problem?

In Windows 7, open **Command Prompt as administrator** and run these two lines. They export the key as SYSTEM, the only account that can read it:

```
schtasks /create /tn LsaExport /sc once /st 23:59 /ru SYSTEM /tr "reg export HKLM\SECURITY\Policy\SecDesc C:\sd.reg /y" /f
schtasks /run /tn LsaExport
```

Then run `type C:\sd.reg` and look at the first line that starts with `@=hex(0):`.

- If it ends `02,00,a4,\`, you very likely have this problem.
- If it ends `02,00,98,\` or anything else, you probably don't. The script below checks it properly either way.

Clean up with `schtasks /delete /tn LsaExport /f` and `del C:\sd.reg`.

## Who this affects

This is **not** a general Windows 7 → 8 problem. A Windows 7 that was installed clean has a correctly sized list. Most real upgrades in 2012–13 went through fine.

It was found on a Windows 7 whose security database was **created by Windows 2000 and carried forward through in-place upgrades**: 2000 Professional → XP Professional SP3 → Vista SP2 → 7 Professional SP1. That machine was a VirtualBox VM. It was taken all the way from MS-DOS 6.22 through every Windows release to Windows 10, all 32-bit and all in-place.

One of those older versions wrote the Policy permission list with 12 bytes of unused space at the end. Windows 2000, XP, Vista and 7 all ignore that space. Windows 8's conversion code is the first thing that trips over it.

So expect it on any Windows 7 whose history goes back to Windows 2000 or XP through in-place upgrades. Examples are retro "upgrade chain" projects, or a very old office PC upgraded over the years.

It is **confirmed on one machine**. If you hit it, please open an issue so others know. Do the same if you find it isn't there on a machine with that history.

Unknown so far:

- Whether upgrading such a Windows 7 **straight to Windows 10**, skipping 8, hits the same hang.
- Which exact older version introduced the extra space.

## The cause, step by step

### What gets converted

Windows keeps its local security policy in the **LSA policy database**, under `HKLM\SECURITY\Policy`. It's managed by `lsass.exe` (the Local Security Authority) through `lsasrv.dll`. The database has a revision number (`PolRevision`), and Windows 8 uses a newer revision than Windows 7.

So on the **first boot after an in-place upgrade**, `lsass.exe` converts the old database step by step. You can see the messages in `lsasrv.dll`: "Current LSA DB revision is %d, this needs upgrading" and "Starting upgrade of LSA DB to revision %d...".

Everything else in Windows waits on `lsass.exe` at that point. If it never finishes, the only processes running are `services.exe -setup` and `lsass.exe -setup`, and the screen stays black.

### The permission list

The Policy object's security descriptor is stored in `HKLM\SECURITY\Policy\SecDesc`. Its permission list is the DACL (discretionary access control list). It starts with an 8-byte header:

| Bytes | Field | Value on the affected machine |
| --- | --- | --- |
| 1 | ACL revision | `02` |
| 1 | padding | `00` |
| 2 | **AclSize**, the declared size of the whole list | `a4 00` = **164 bytes** |
| 2 | AceCount, the number of entries | `07 00` = 7 |
| 2 | padding | `00 00` |

After the header come the entries (ACEs), and each one starts with its own size. On the affected machine:

| # | Type | Who | Access mask | Size |
| --- | --- | --- | --- | --- |
| 0 | Deny | Anonymous Logon (`S-1-5-7`) | `0x800` | 20 |
| 1 | Allow | `S-1-5-17` | `0x1000` | 20 |
| 2 | Allow | Administrators (`S-1-5-32-544`) | `0xf1fff` | 24 |
| 3 | Allow | Everyone (`S-1-1-0`) | `0x20801` | 20 |
| 4 | Allow | Anonymous Logon (`S-1-5-7`) | `0x801` | 20 |
| 5 | Allow | Local Service (`S-1-5-19`) | `0x1000` | 20 |
| 6 | Allow | Network Service (`S-1-5-20`) | `0x1000` | 20 |

The 8-byte header plus 144 bytes of entries is **152 bytes**, but the list declares **164**. The 12 bytes after the last entry are all zeros.

![Policy DACL byte layout: header, seven entries totalling 152 bytes, then 12 zero bytes inside a declared size of 164](images/dacl-layout.svg)

### Why Windows 7 doesn't care and Windows 8 does

Windows normally walks a DACL by **entry count**: it reads 7 entries and stops. The 12 spare bytes are never touched, so Windows 2000 through 7 work perfectly with this list.

Windows 8's conversion step for this revision is different. It rebuilds the Policy DACL by copying the old entries into a new list with `ntdll!RtlAddAce`. As the amount of entry data to copy, it passes the old list's **declared size** (`AclSize - 8`), not the 144 bytes the 7 entries really use.

`RtlAddAce` walks entries until it has covered all that data. After the 7th entry it reaches the 12 zero bytes and reads them as an entry whose size is **0**. Moving forward by 0 bytes leaves it on the same spot, so it reads the same "entry" again, forever. `lsass.exe` spins in that loop, and Windows never gets past the black screen.

```mermaid
flowchart LR
    A["First boot of Windows 8<br/>lsass.exe converts<br/>the policy database"] --> B["Copy the old DACL's<br/>entries: AclSize − 8<br/>= 156 bytes"]
    B --> C{"156 bytes<br/>covered?"}
    C -- "yes" --> OK["Conversion done<br/>setup continues"]
    C -- "no" --> D["Read the next<br/>entry's size"]
    D -- "entries 1–7" --> E["Size 20 or 24<br/>step forward"]
    E --> C
    D -- "after 144 bytes" --> F["Zero bytes: size 0<br/>step forward 0"]
    F -- "never reaches 156" --> C

    classDef bad fill:#f9bebe,stroke:#b03a3a,color:#111,stroke-width:2px
    classDef good fill:#caecc8,stroke:#3f8a3a,color:#111
    class F bad
    class OK good
```

### The fix

In Windows 7, **before** upgrading, change the declared size from 164 to 152 (hex `a4` to `98`). The 12 bytes were unused padding, so no permission changes and Windows 7 keeps working exactly as before. Windows 8's conversion then copies exactly the 7 real entries and finishes in seconds.

Once Windows 8 has converted the database, the problem is gone for good. Upgrades to 8.1 and 10 afterwards don't need anything.

## Fix with the script

`LsaFix.cmd` and `LsaFix.ps1` do the check and the fix for you. The script works out the size from the actual entries, so it doesn't rely on the value being `a4`. It refuses to change anything that doesn't match this exact flaw.

### Before you start

- **Take a full backup or a VM snapshot.** This edits the security database. The script keeps its own backup too, but a snapshot is the real safety net.
- You need an administrator account on Windows 7. Nothing else needs installing: it uses the PowerShell 2.0 built into Windows 7.

### Getting the files

1. Download **`LsaFix-v1.0.0.zip`** from the [latest release](https://github.com/diggdirk04/windows-8-upgrade-black-screen-fix/releases/latest). It unzips to a `LsaFix` folder with both scripts and a short READ-ME-FIRST.txt, with the Windows line endings batch files need.

   **Code → Download ZIP** on the main page also works. Don't copy the scripts out of the "raw" view, which gives the wrong line endings.
2. Get the two files into Windows 7. A USB stick, a network share or a VirtualBox shared folder all work. So does an ISO containing them, attached to the VM's CD drive.

### Running it

1. Create the folder **`C:\LsaFix`** and put **`LsaFix.cmd`** and **`LsaFix.ps1`** in it. The folder name matters, because the scripts look there.
2. Right-click **`LsaFix.cmd`** and choose **Run as administrator**. Click Yes if User Account Control asks.
3. It runs a check first and prints the result. One of three things happens:

   **The list is fine:**
   ```
   ---- Check ----
   LsaFix, mode Check, 12/17/2026 12:00:00
   DACL at offset 20, revision 2, 7 entries.
   Declared size: 152 bytes. Entries use: 152 bytes.
   RESULT: OK - the sizes match. No fix needed.
   ```
   Nothing was changed. Your hang, if you have one, has a different cause.

   **The list has the flaw:**
   ```
   ---- Check ----
   LsaFix, mode Check, 12/17/2026 12:00:00
   DACL at offset 20, revision 2, 7 entries.
   Declared size: 164 bytes. Entries use: 152 bytes.
   RESULT: NEEDS FIX - 12 extra zero bytes would make the Windows 8 upgrade hang.

   Take a VirtualBox snapshot before applying the fix.
   Apply the fix now [Y,N]?
   ```
   Press **Y**. It backs up the key, applies the fix, then exports the key again and checks it:
   ```
   ---- Apply ----
   ...
   Backup saved to C:\LsaFix\sd-backup-20261217-120005.reg
   After the fix: declared size 152 bytes, entries use 152 bytes.
   RESULT: FIXED - the Windows 8 'keep everything' upgrade can go ahead.
   ```

   **Something else is wrong:** it prints `ERROR:` and a reason, for example that the extra bytes aren't zeros. Nothing was changed. Please open an issue with the message.

   The numbers and dates above are examples; yours may differ.

4. Run Windows 8 `setup.exe` from inside Windows 7 again and choose **"Keep Windows settings, personal files and apps"**.
5. Once Windows 8 is installed and working, delete `C:\LsaFix`.

### What the script does, exactly

`LsaFix.cmd`:

1. Checks that it's running as administrator and that `C:\LsaFix\LsaFix.ps1` exists.
2. Creates a one-time scheduled task named `LsaFix` that runs `LsaFix.ps1 -Mode Check` as **SYSTEM**. Even administrators can't read `HKLM\SECURITY`, but SYSTEM can.
3. Starts the task and waits up to about 90 seconds for it to finish. Then it deletes the task and shows the log.
4. If the check says NEEDS FIX, it asks Y/N. On Y, it does the same again with `-Mode Apply`.

`LsaFix.ps1`:

1. Exports `HKLM\SECURITY\Policy\SecDesc` with `reg export` to `C:\LsaFix\sd-current.reg`.
2. Reads the `@=hex(0):` value back into bytes. It checks that this is a self-relative security descriptor with a DACL.
3. Finds the DACL and reads its declared size and entry count. It walks the entries, adding up their sizes, and rejects any entry whose size is under 8 or not a multiple of 4.
4. Compares the totals:
   - **Equal:** reports OK and stops.
   - **Entries bigger than the declared size:** reports an ERROR and stops.
   - **Declared size bigger:** checks that every spare byte is zero. If any isn't, it reports an ERROR and stops.
5. In Apply mode only:
   1. Copies the export to `sd-backup-<date>-<time>.reg`.
   2. Writes the corrected size into the two size bytes. Everything else stays byte-for-byte the same.
   3. Saves the result as `sd-fixed.reg` and imports it with `reg import`.
   4. Exports the key again to `sd-after.reg` and re-reads it. It reports FIXED only if the sizes now match.
6. Writes everything to `C:\LsaFix\log.txt`.

## Fix by hand

This is the same fix done manually, if you'd rather not run a script. Open **Command Prompt as administrator** in Windows 7 and type each command on its own line.

1. **Export the key as SYSTEM:**

   ```
   schtasks /create /tn LsaExport /sc once /st 23:59 /ru SYSTEM /tr "reg export HKLM\SECURITY\Policy\SecDesc C:\sd.reg /y" /f
   schtasks /run /tn LsaExport
   ```

2. **Keep a copy:** `copy C:\sd.reg C:\sd-backup.reg`
3. **Open it in Notepad.** Start Notepad with **Run as administrator**, then choose **File → Open**. Set the file type to **All Files** and open `C:\sd.reg`.

   Don't double-click the file. That asks Registry Editor to import it as a normal user, which fails with a "Cannot import" error. The error is harmless, but it isn't what you want.
4. **Edit one value.** The first data line starts `@=hex(0):` and ends `02,00,a4,\`. Change `a4` to `98`, so it ends `02,00,98,\`. Change nothing else, and save.

   If the line ends with anything other than `02,00,a4,\`, stop: your list is different, and this exact edit doesn't apply. Use the script instead, which works out the correct value or tells you it can't.
5. **Import it as SYSTEM:**

   ```
   schtasks /create /tn LsaImport /sc once /st 23:59 /ru SYSTEM /tr "reg import C:\sd.reg" /f
   schtasks /run /tn LsaImport
   ```

6. **Check it worked.** Export again with `schtasks /run /tn LsaExport`, then run `type C:\sd.reg`. The first data line should now end `02,00,98,\`.
7. **Clean up:**

   ```
   schtasks /delete /tn LsaExport /f
   schtasks /delete /tn LsaImport /f
   ```

   Keep `C:\sd-backup.reg` until Windows 8 is installed.

**Common mistakes:**
- typing two commands on one line
- writing `schtask` instead of `schtasks`
- leaving a space in `C: \sd.reg`

Each command goes on its own line, exactly as shown.

## Undoing the fix

To put the original value back before upgrading, import your backup as SYSTEM, the same way as above:

```
schtasks /create /tn LsaUndo /sc once /st 23:59 /ru SYSTEM /tr "reg import C:\LsaFix\sd-backup-20261217-120005.reg" /f
schtasks /run /tn LsaUndo
schtasks /delete /tn LsaUndo /f
```

Use your own backup's file name from the script's log, or `C:\sd-backup.reg` if you did it by hand. Restoring a VM snapshot or full backup is simpler still.

## Things that do not help

All of these were tried on the affected machine before the real cause was found. None of them changed the hang, so you can skip them:

- turning PAE/NX on or off
- switching the VirtualBox graphics controller (VBoxVGA, VBoxSVGA)
- changing the paravirtualization interface
- dropping to 1 CPU and removing network, audio and USB
- changing the CPU profile the VM reports
- turning HPET on
- forcing a different HAL with `bcdedit`
- setting `MIG_UPGRADE_IGNORE_PLUGINS`, or renaming the Windows Media DRM folder, to get around the DRM migration plug-in error in the logs
- waiting longer (45+ minutes)

None of these could have mattered. `lsass.exe` was stuck in a pure software loop over 12 zero bytes, with no hardware involved.

## How the cause was found

1. **Rule out the obvious.** Logs, drivers and VM settings were all tried and changed nothing (see above). "Keep personal files only" and "Nothing" both worked. That pointed at something carried over from Windows 7 rather than at hardware.
2. **Freeze the hung machine.** At the black screen, the VM's memory was dumped with `VBoxManage debugvm "<vm>" dumpvmcore --filename hang.elf`. `VBoxManage debugvm "<vm>" stack` showed where the CPU was.
3. **See what was running.** Volatility 3 on the dump showed only 9 processes, including `services.exe -setup` (one thread) and `lsass.exe -setup`. Everything else was waiting on LSASS.
4. **Find the stuck code.** Microsoft's public symbols for `lsasrv.dll` and `ntdll.dll` put `lsass.exe` inside the LSA database upgrade. It was in a function that rebuilds the Policy DACL and calls `ntdll!RtlAddAce` with the old list's declared size minus 8.
5. **Look at the data it was reading.** The Windows 7 `SECURITY` hive was saved with `reg save HKLM\SECURITY security.hiv` from a SYSTEM prompt. It showed the Policy DACL: 7 entries totalling 152 bytes inside a declared 164, with 12 zero bytes at the end.
6. **Fix and confirm.** After the size was changed to 152 in Windows 7, the same Windows 8 media completed a full "Keep Windows settings, personal files and apps" upgrade with everything carried over. Windows 8.1 and Windows 10 upgrades afterwards also went through normally.

## Questions

**Is this safe?**
It changes two bytes: the declared length of one permission list, shrunk to exactly fit the entries already in it. No permission is added, removed or changed. The script refuses to edit unless the spare bytes are all zeros, keeps a backup, and checks the result. Take a snapshot or backup anyway, since this is the security database.

**Will this fix any Windows 8 upgrade that hangs on a black screen?**
No, it fixes this one cause. If the script reports OK, your list is fine and the hang has a different cause, often a driver. Check `setuperr.log`, and try uninstalling third-party drivers and antivirus first.

**Does it apply to Windows 8.1 media?**
Possibly. Upgrading from Windows 7 straight to 8.1 should run the same kind of conversion, but that path wasn't tested. If the script says NEEDS FIX, fixing it first can't hurt.

**Does it apply to 64-bit Windows?**
The data format is the same on 32-bit and 64-bit, and the script doesn't depend on either. Only 32-bit was tested.

**Why does it need a scheduled task?**
`HKLM\SECURITY` is readable only by the SYSTEM account, not by administrators. A one-time scheduled task set to run as SYSTEM is a built-in way to get there, without extra tools like PsExec. The scripts delete their tasks afterwards.

**I already upgraded with "Keep personal files only". Can I still use this?**
Not on that Windows 8 system: it already has a newly made database without the flaw. The fix only matters on the Windows 7 you are upgrading from. If you have a backup of that Windows 7, restore it, apply the fix, and upgrade again with "keep everything".

## Files in this repository

| File | What it is |
| --- | --- |
| `LsaFix.cmd` | The launcher. Run as administrator from `C:\LsaFix`. |
| `LsaFix.ps1` | The check and fix, run as SYSTEM by the launcher. PowerShell 2.0 compatible. |
| `CHAIN.md` | The full MS-DOS 6.22 → Windows 10 upgrade chain, stage by stage. |
| `images/dacl-layout.svg` | The byte-layout picture above. |
| `.github/workflows/release.yml` | Builds the release ZIP and publishes a GitHub release when the version in it changes. |
| `.github/release-notes/` | The notes for each release. |
| `LICENSE` | The Unlicense: public domain, use it for anything. |
| `.gitattributes` | Makes downloads use Windows line endings. |
| `README.md` | This page. |

Did this help, or did you find a machine where it doesn't match? Please open an issue with your Windows history (which versions it was upgraded through) and the script's output. That's how we'll learn how common this is.

## License

Public domain, under [the Unlicense](LICENSE). Copy, change, share or sell it for any purpose, no credit required. It comes with no warranty, so take a backup or snapshot before running it.
