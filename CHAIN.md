# The full upgrade chain: MS-DOS 6.22 to Windows 10 on one VirtualBox VM

This is the complete, tested walkthrough of the project where the Windows 8 hang was found. One virtual machine is upgraded **in place** from MS-DOS 6.22 through every major Windows release to Windows 10, keeping the same files the whole way. It follows the idea of the Some Ordinary Gamers video, and fills in what was needed to make every step work on a modern host.

It covers the VM settings to change before each stage, the exact media to use, every step that worked, and every problem hit along the way with its fix. Steps that were tried and didn't help are left out, except the Windows 8 ones listed in the [README](README.md#things-that-do-not-help).

**Contents**

- [The route at a glance](#the-route-at-a-glance)
- [Tested on](#tested-on)
- [Media you need](#media-you-need)
- [Rules for the whole chain](#rules-for-the-whole-chain)
- [Create the VM](#create-the-vm)
- [Stage 1: MS-DOS 6.22](#stage-1-ms-dos-622)
- [Stages 2–3: Windows 1.0 and 2.0](#stages-23-windows-10-and-20)
- [Stages 4–5: Windows 3.0 and 3.11](#stages-45-windows-30-and-311)
- [Stage 6: Windows 95](#stage-6-windows-95)
- [Stage 7: Windows 98 FE, then 98 SE](#stage-7-windows-98-fe-then-98-se)
- [Stage 8: FAT32, then Windows Me](#stage-8-fat32-then-windows-me)
- [Stage 9: Grow the disk, then Windows 2000](#stage-9-grow-the-disk-then-windows-2000)
- [Stage 10: Windows XP](#stage-10-windows-xp)
- [Stage 11: Windows Vista](#stage-11-windows-vista)
- [Stage 12: Windows 7](#stage-12-windows-7)
- [Stage 13: Windows 8](#stage-13-windows-8)
- [Stage 14: Windows 8.1](#stage-14-windows-81)
- [Stage 15: Windows 10](#stage-15-windows-10)
- [Settings at a glance](#settings-at-a-glance)
- [Troubleshooting](#troubleshooting)

---

## The route at a glance

```mermaid
flowchart TB
    subgraph S1["DOS and 16-bit Windows · 8 MB · 2 GB FAT16"]
        direction LR
        DOS["MS-DOS 6.22"] --> W1["Windows 1.0"] --> W2["Windows 2.0"] --> W30["Windows 3.0"] --> W311["Windows 3.11"]
    end
    subgraph S2["Windows 9x · patch setup files with Patcher9x first"]
        direction LR
        W95["Windows 95<br/>32 MB"] --> W98FE["98 FE<br/>64 MB"] --> W98SE["98 SE<br/>FAT32"] --> ME["Me<br/>128 MB"]
    end
    subgraph S3["Windows NT · disk grown to 50 GB"]
        direction LR
        W2K["2000 Pro<br/>256 MB · NTFS"] --> XP["XP Pro SP3<br/>2 GB · 2 CPUs"] --> VISTA["Vista SP2<br/>3 GB"] --> W7["7 Pro SP1<br/>3 GB"]
    end
    subgraph S4["Windows 8 onward · PAE/NX required"]
        direction LR
        W8["8 Pro<br/>LSA fix first"] --> W81["8.1 Pro<br/>personal files only"] --> W10["10 Pro 1607"]
    end
    S1 --> S2 --> S3 --> S4

    classDef dos fill:#e0e0e0,stroke:#555,color:#111
    classDef w16 fill:#cce3fd,stroke:#3b6ea8,color:#111
    classDef w9x fill:#f9dca4,stroke:#a8772b,color:#111
    classDef nt fill:#caecc8,stroke:#3f8a3a,color:#111
    classDef fix fill:#f9bebe,stroke:#b03a3a,color:#111,stroke-width:3px
    class DOS dos
    class W1,W2,W30,W311 w16
    class W95,W98FE,W98SE,ME w9x
    class W2K,XP,VISTA,W7,W81,W10 nt
    class W8 fix
```

The four rows are the four big jumps:

1. **DOS and 16-bit Windows.** Each Windows installs over the last into `C:\WINDOWS`, on a 2 GB FAT16 disk with 8 MB of memory.
2. **Windows 9x.** 95, 98 and Me crash on a modern CPU unless their setup files are patched first with Patcher9x. The disk is converted to FAT32 so it can grow later.
3. **Windows NT.** The disk grows to 50 GB, and Windows 2000 converts it to NTFS. From here every version is NT-based.
4. **Windows 8 onward.** These need PAE/NX. On this chain, Windows 8's "keep everything" upgrade hangs unless the LSA policy fix in this repository is applied first.

## Tested on

- **Host:** Linux (an Arch-based distribution) on an AMD Ryzen 9 9950X.
- **Hypervisor:** VirtualBox 7.x.
- **Guest:** every version 32-bit, US English, Professional editions from 2000 on.

Other hosts should work the same. The Windows 95/98/Me CPU-speed problem appears on any modern fast CPU.

## Media you need

All 32-bit and in the same language.

| Stage | Media |
| --- | --- |
| 1 | MS-DOS 6.22 floppy images (3 disks) |
| 2–5 | Windows 1.0x, 2.0x, 3.0 and 3.11 floppy images |
| 6–8 | [Patcher9x](https://github.com/JHRobotics/patcher9x) boot floppy (0.9 or later) |
| 6 | Windows 95 CD/ISO |
| 7 | Windows 98 First Edition **Retail Upgrade** CD, then a 98 Second Edition **Retail Upgrade** or **Second Edition Updates** CD |
| 8 | Windows Me CD |
| 9 | GParted Live **i686** (32-bit) ISO, Windows 2000 Professional CD |
| 10 | Windows XP Professional, ideally with SP3 built in |
| 11 | Windows Vista Business or Ultimate **with SP2** (`with_sp2` in the file name) |
| 12 | Windows 7 Professional or Ultimate **with SP1** (`with_sp1`) |
| 13 | Windows 8 retail x86 (holds 8 and 8 Pro) |
| 14 | `en_windows_8.1_with_update_x86_dvd_6051550.iso` (retail 8.1 and 8.1 Pro) |
| 15 | `en_windows_10_multiple_editions_version_1607_updated_jul_2016_x86_dvd` (3.4 GB) |

For Vista onward, avoid volume-licence (`vl`), Enterprise, `_n_`, checked/debug and x64 files. They either won't upgrade the edition you have or won't run on a 32-bit chain.

## Rules for the whole chain

**Keep the editions on one line,** or setup refuses to keep files and programs:

```mermaid
flowchart LR
    A["2000 Professional"] --> B["XP Professional"] --> C["Vista Business<br/>or Ultimate"] --> D["7 Professional<br/>or Ultimate"] --> E["8 Pro"] --> F["8.1 Pro"] --> G["10 Pro"]
```

**Never change these three after creating the VM:** legacy BIOS (EFI off), the IDE disk controller, and I/O APIC on. Windows 2000 and XP pick their core system driver (the HAL) and disk driver from them, and changing one later stops Windows from booting.

**Habits that save the project:**

- **Snapshot after every stage that works** (Machine → Take Snapshot). A failed upgrade then costs minutes, not the whole chain.
- **Change VM settings only with the VM powered off,** not in a saved state. Restoring a snapshot also restores the settings saved with it.
- **Keep a proof folder** with a Notepad text file and a Paint picture, and add a line and a doodle at every stage. That's the evidence it was a real upgrade chain. The video used `C:\MUDA`. This run kept it in a folder inside `C:\Windows`, which needs administrator rights to edit from Vista on (see [Stage 11](#stage-11-windows-vista)).
- **Leave VirtualBox Guest Additions out until Windows 10.** Their drivers are a common reason an upgrade rolls back. If you do install them, uninstall them before the next upgrade.

## Create the VM

| Setting | Where in VirtualBox | Value |
| --- | --- | --- |
| Type / Version | General → Basic | Microsoft Windows / Other Windows (32-bit) |
| Base memory | System → Motherboard | 8 MB |
| Boot order | System → Motherboard | Floppy, Optical, Hard Disk |
| Chipset | System → Motherboard | PIIX3 |
| Pointing device | System → Motherboard | PS/2 Mouse |
| I/O APIC | System → Motherboard | **On, for good** |
| EFI | System → Motherboard | **Off, for good** |
| Processors | System → Processor | 1 |
| PAE/NX | System → Processor | On (old versions ignore it; Windows 8 and later need it) |
| Graphics controller | Display → Screen | VBoxVGA, 16 MB, 3D off |
| Hard disk | Storage | New VDI, dynamically allocated, **2 GB**, on the IDE controller (PIIX4) |
| Floppy | Storage | Add a floppy controller (I82078) with an empty drive |
| CD/DVD | Storage | Empty drive on the IDE controller |
| Audio | Audio | Sound Blaster 16 |
| Network | Network | Adapter 1 off until XP |
| USB | USB | Off |

**Why 2 GB and 8 MB:** MS-DOS formats with FAT16, which tops out at 2 GB. With 64 MB of memory, DOS's memory driver (HIMEM) made boots take over 5 minutes, so the chain starts at 8 MB. Memory goes up stage by stage, and the disk grows to 50 GB before Windows 2000.

## Stage 1: MS-DOS 6.22

**Settings change:** none.

1. Insert MS-DOS disk 1 (Devices → Floppy Drives → Choose a disk file) and start the VM.
2. Let setup partition and format the drive. It restarts once after partitioning.
3. Swap to disks 2 and 3 through the same menu when asked.
4. Remove the floppy and reboot. You should land at `C:\>`.
5. Create the proof folder, for example `md C:\MUDA`.
6. Snapshot: **DOS**.

## Stages 2–3: Windows 1.0 and 2.0

**Settings change:** none.

**Fix the mouse first.** Windows 1.0's own mouse driver doesn't work in VirtualBox. On the host, copy `MOUSE.DRV` from the Windows 2.0 disk images onto the Windows 1.0 setup disk image (WinImage on Windows, or `mcopy` from mtools on Linux and macOS).

1. Insert Windows 1.0 disk 1, type `A:` then `SETUP`.
2. Install to `C:\WINDOWS`. Pick your region, the Microsoft Mouse, and the display option for 64 KB of video memory.
3. Swap floppies as asked, remove the floppy and reboot.
4. Start Windows with `cd \WINDOWS` then `WIN`.
5. In Notepad, save the proof text file (for example `C:\MUDA\MUDA.TXT`) with the line "Windows 1.0". In Paint, draw something and save it in the same folder. It saves as `.MSP`.
6. Snapshot: **Win 1.0**.
7. Run Windows 2.0 setup the same way, with the same answers and the same `C:\WINDOWS` directory. Setup merges into the existing Windows directory, which is what makes it an upgrade.
8. Add "Windows 2.0" to the text file. Snapshot: **Win 2.0**.

## Stages 4–5: Windows 3.0 and 3.11

**Settings change:** none; 8 MB is plenty.

1. Run Windows 3.0 setup from `A:` and keep the directory as `C:\WINDOWS`.
2. Enter a user and company name when asked. They carry all the way to Windows 10.
3. Start with `WIN`. Add "Windows 3.0" to the text file.
4. Open the `.MSP` drawing in Paintbrush and save it as `.BMP`. That format carries through to Windows 10.
5. Snapshot: **Win 3.0**.
6. Install 3.11 the same way over `C:\WINDOWS`. Update the text file and snapshot **Win 3.11**.

## Stage 6: Windows 95

**Settings change:** memory 8 MB → 32 MB.

Windows 95, 98 and Me were written for CPUs thousands of times slower than today's. Unpatched, they crash at first boot with **"Windows protection error"**. The reliable method is to copy the setup files to the hard disk, patch them with [Patcher9x](https://github.com/JHRobotics/patcher9x), and run setup from the patched copy. Then the installed system is patched from the start.

```mermaid
flowchart LR
    A["Boot Patcher9x floppy<br/>option 1: FreeDOS + CD"] --> B["Copy setup folder<br/>from CD to C:"] --> C["patch9x<br/>option 4: patch CABs"] --> D["Remove floppy<br/>run setup from C:"] --> E["After install:<br/>patch9x option 2<br/>to check"]
```

1. Insert the Patcher9x floppy and the Windows 95 ISO. Start the VM and choose **option 1** (FreeDOS with CD-ROM).
2. Run `md C:\WIN95`, then `copy D:\WIN95\*.* C:\WIN95` (note the space before `C:`).
3. Run `patch9x`, enter `C:\WIN95` as the path, choose **4**, answer **Y**.
4. Remove the floppy and reset. At the **MS-DOS 6.22** `C:\>` prompt (not inside Windows 3.11), run `C:\WIN95\SETUP.EXE`.

   Don't start setup from the Patcher9x floppy's FreeDOS: ScanDisk stops with "found a compressed volume or a disk-cache utility". If ScanDisk still complains from MS-DOS, use `C:\WIN95\SETUP.EXE /is`.
5. Keep `C:\WINDOWS` as the folder and enter the CD key.
6. At the desktop, check the patch: boot the floppy, option 1, run `patch9x`, press Enter for `C:\Windows\System`, choose **2**, answer **Y**.
7. Windows 95 often can't power the VM off. If the shutdown screen stays up, wait until the disk light has been idle for about 30 seconds, then power off from VirtualBox.
8. Add "Windows 95" to the text file and add to the drawing. Snapshot: **Win 95**.

## Stage 7: Windows 98 FE, then 98 SE

**Settings change:** memory 32 MB → 64 MB.

Same patch-first method, with a separate folder for each disc, because both discs use the same file names.

**Windows 98 First Edition** (Retail Upgrade disc):

1. Boot the Patcher9x floppy, option 1, with the 98 FE ISO mounted. Run `md C:\W98FE`, then `copy D:\WIN98\*.* C:\W98FE`, then `patch9x` → `C:\W98FE` → **4** → **Y**.
2. Remove the floppy, boot Windows 95, and run Start → Run → `C:\W98FE\SETUP.EXE`. Upgrade the existing Windows and enter the CD key.
3. If setup asks for the "Windows 98 CD-ROM" during hardware detection, set "Copy files from" to `C:\W98FE`.
4. Let "Setting up hardware and finalizing settings" finish. Reset only if the disk light has been idle for 10 minutes or more.
5. Patch check at the desktop (floppy → `patch9x` → Enter → **2** → **Y**). Control Panel → System should show **4.10.1998**.
6. Update the text file. Snapshot: **Win 98 FE**.

**Windows 98 Second Edition:**

Use a **Retail Upgrade** or **Second Edition Updates** (FE → SE) disc. A Full or OEM SE disc may refuse to upgrade 98 FE with error **SU0168**. The Updates disc has the same `WIN98` folder of CABs, so the same method works. If you installed Internet Explorer 5 on 98 FE, uninstall it first.

1. Patcher9x floppy, option 1, SE ISO mounted: `md C:\W98SE`, `copy D:\WIN98\*.* C:\W98SE`, then `patch9x` → `C:\W98SE` → **4** → **Y**.
2. Remove the floppy and boot 98 FE, leaving the ISO mounted. Close the autorun window if it opens, then run Start → Run → `C:\W98SE\SETUP.EXE`.
3. Enter the key that came with the disc. Point any request for files to `C:\W98SE`.
4. Let it finish, including the Internet Explorer 5 setup, without resets.
5. Patch check. Control Panel → System should show **4.10.2222 A**.
6. Update the text file. Snapshot: **Win 98 SE**. You can delete `C:\W98FE` now.

If you install Windows 98 updates later, run the patch check again. Some updates put back unpatched files.

## Stage 8: FAT32, then Windows Me

**Settings change:** memory 64 MB → 128 MB, after the conversion and before installing Me.

Convert the disk to FAT32 now, while in 98, so it can grow past 2 GB before Windows 2000.

1. In 98 SE, open Start → Programs → Accessories → System Tools → **Drive Converter (FAT32)**. Convert `C:` and restart when asked. It takes seconds in a VM.
2. Shut down, raise memory to 128 MB, and snapshot **98 SE FAT32**.
3. Patcher9x floppy, option 1, with the Me ISO mounted. Me's setup folder is **`WIN9X`**, not `WIN98`: run `md C:\WINME`, then `copy D:\WIN9X\*.* C:\WINME`, then `patch9x` → `C:\WINME` → **4** → **Y**.
4. Remove the floppy, boot 98 SE, and run Start → Run → `C:\WINME\SETUP.EXE`. Upgrade, and let it finish without resets.
5. Patch check. Add "Windows Me" to the text file and update the drawing.
6. Snapshot: **Win Me**, as soon as it boots cleanly, because Me is known to be unstable. You can delete `C:\W98SE` now.

## Stage 9: Grow the disk, then Windows 2000

**Settings change:** disk 2 GB → 50 GB; memory 128 MB → 256 MB before installing 2000.

**Grow the disk (VM powered off):**

1. **Back up first:** Machine → Clone → "Current machine state". VirtualBox won't resize a disk that has snapshots, so you need this copy before the next step.
2. Delete the snapshots on the original VM. Deleting merges them into the disk, and your current state stays.
3. Resize the disk to 50 GB: File → Tools → Media, select the disk, set Size, Apply. Or on the host: `VBoxManage modifymedium disk "path/to/disk.vdi" --resize 51200`.
4. Insert the **i686** GParted Live ISO. Raise memory to 512 MB for now, because GParted won't boot with 128 MB. Start the VM.
5. In GParted, resize the FAT32 partition to fill the disk, then Apply. Shut down and remove the ISO.
6. Set memory to 256 MB. Boot Me and check that `C:` shows about 50 GB. Let ScanDisk run if it starts. Snapshot: **Me 50 GB**.

**Install Windows 2000 Professional:**

Microsoft never listed Me as an upgrade source for 2000, because Me came out later. Setup upgrades it anyway.

1. In Me, insert the 2000 ISO and run setup from inside Windows. Choose **Upgrade**.
2. The compatibility report shows warnings. Continue past them.
3. Say **Yes** when setup offers to convert the drive to NTFS. It converts during the next restart.
4. Add "Windows 2000" to the text file and update the drawing.
5. Snapshot: **Win 2000**.

This is the switch from DOS-based Windows to the NT line that every later version builds on. **Note:** the security database that later causes the Windows 8 hang is created here, during this upgrade.

## Stage 10: Windows XP

**Settings change (VM off):** memory → 2 GB; processors → 2; video memory → 64 MB; Network Adapter 1 on, set to **PCnet-FAST III** (XP has its driver built in); Version → Windows XP (32-bit).

1. Boot 2000, insert the XP Professional ISO and run setup from inside Windows. Choose **Upgrade**.
2. Use a disc with **SP3** built in if you can. Vista's upgrade needs XP SP2 or later, so this saves a separate service-pack install.
3. When it finishes, open Task Manager → Performance. If it shows only one CPU graph, open Device Manager → Computer, update the driver, choose **ACPI Multiprocessor PC**, and reboot. 2000 was installed with one CPU and XP keeps that setting.
4. Add "Windows XP" to the text file and update the drawing.
5. Snapshot: **Win XP**.

## Stage 11: Windows Vista

**Settings change (VM off):** memory → 3 GB (about the most 32-bit Windows can use); processors → 2; graphics → VBoxSVGA, 128 MB; network → Intel PRO/1000 MT Desktop; audio → Intel HD Audio; Version → Windows Vista (32-bit).

**ISO:** English, x86, retail Vista **with SP2** (`with_sp2`), Business or Ultimate.

1. Boot XP, insert the Vista ISO and run setup from inside Windows. Choose **Upgrade**.
2. Expect several restarts and 30 minutes or more.
3. Add "Windows Vista" to the text file and update the drawing.
4. Snapshot: **Win Vista**.

**Saving the proof files from Vista on:** User Account Control blocks Notepad and Paint from saving into protected folders such as `C:\Windows`. Right-click Notepad or Paint, choose **Run as administrator**, then open the file with File → Open, setting the type to **All Files**. This applies to every later stage.

## Stage 12: Windows 7

**Settings change (VM off):** Version → Windows 7 (32-bit). Everything else stays as for Vista.

**ISO:** English, x86, retail Windows 7 **with SP1** (`with_sp1`), Professional or Ultimate to match Vista.

1. Check that Vista has SP1 or SP2 (Start → right-click Computer → Properties).
2. Insert the Windows 7 ISO and run setup from inside Vista. Choose **Upgrade**.
3. Allow 30 to 60 minutes.
4. Add "Windows 7" to the text file and update the drawing.
5. Snapshot: **Win 7**.

## Stage 13: Windows 8

**Settings change (VM off):** confirm **PAE/NX is on**; Version → Windows 8 (32-bit); 3 GB, 2 CPUs. Windows 8 is the first version that refuses to install without PAE, NX and SSE2.

This run switched the graphics controller to **VBoxVGA** while troubleshooting and stayed on it through Windows 10. It works fine, though it wasn't the fix.

**Before running setup, in Windows 7:**

- [ ] Guest Additions uninstalled and the VM rebooted
- [ ] At least 20 GB free on `C:`
- [ ] Any antivirus uninstalled
- [ ] **LSA policy fix applied** (see below)
- [ ] Snapshot taken: **Win 7 ready for 8**

**Apply the LSA policy fix.** On this chain, the full "Keep Windows settings, personal files and apps" upgrade hangs forever on a black screen without it. The [README](README.md) explains why, and the [LsaFix script](README.md#fix-with-the-script) checks and fixes it in a minute. You can also [do it by hand](README.md#fix-by-hand).

**Then upgrade:**

1. Insert the Windows 8 ISO: English, x86, retail media that holds Windows 8 and 8 Pro. Your Pro key picks the edition.
2. Run `setup.exe` **from inside Windows 7**. Booting from the ISO only offers a clean install.
3. Choose **"Keep Windows settings, personal files and apps"**. With the fix in place, it finishes and everything carries over.
4. Add "Windows 8" to the text file and update the drawing. Snapshot: **Win 8**.
5. Optional: turn network, audio and a second CPU back on one at a time if you changed them, then snapshot **Win 8 ready for 8.1**.

## Stage 14: Windows 8.1

**Settings change:** none.

**ISO:** `en_windows_8.1_with_update_x86_dvd_6051550.iso`. It's retail, holds 8.1 and 8.1 Pro, and includes the 2014 update. You need a **Windows 8.1** key; 8.1 media doesn't accept a Windows 8 key.

Upgrading from 8 with an ISO only offers **"Keep personal files only"**:

```mermaid
flowchart LR
    A["Windows 8"] -->|"8.1 ISO setup:<br/>keep personal files only"| B["Windows 8.1"]
    A -.->|"C:\Users\... (Desktop, Documents)"| K["Kept in place"]
    A -.->|"Folders elsewhere,<br/>e.g. C:\Windows\Journey"| O["Moved to<br/>C:\Windows.old"]
    K --> B
    O -->|"xcopy back"| B
    classDef warn fill:#f9dca4,stroke:#a8772b,color:#111
    class O warn
```

1. Put the proof files somewhere safe first. Your Desktop is safest, because everything under your user folder is kept.
2. Run `setup.exe` from inside Windows 8, enter the 8.1 key, and accept "Keep personal files only".
3. If the proof folder is missing afterwards, copy it back from an administrator Command Prompt, for example:

   ```
   xcopy C:\Windows.old\Windows\Journey C:\Windows\Journey /e /i /h
   ```

   If it was moved to the Desktop, move it back in File Explorer instead (Cut, then Paste into `C:\Windows`, and click Continue at the permission prompt).
4. Add "Windows 8.1" to the text file. Snapshot: **Win 8.1**.

The security database was already converted by Windows 8, so the LSA hang can't happen again here.

## Stage 15: Windows 10

**Settings change (VM off):** Version → Windows 10 (32-bit); 3 GB; 2 CPUs; **network adapter off** for the upgrade, so setup can't download updates partway through.

**ISO:** `en_windows_10_multiple_editions_version_1607_updated_jul_2016_x86_dvd` (3.4 GB). It's retail Home and Pro, 32-bit, version 1607 (Anniversary Update). It's newer and less troublesome than the 2015 (1507) and 1511 discs, and Windows Update can take it to 22H2 afterwards.

1. Check that `C:` has at least 20 GB free and the **Win 8.1** snapshot exists.
2. Attach the ISO, boot 8.1, and run `setup.exe` from the disc.
3. **Updates:** choose **"Not right now"**.
4. **Product key:** enter a Windows 10 Pro key, or click **"I'm reinstalling Windows 10 on this PC"** to skip it. Skipping still upgrades 8.1 Pro to 10 Pro, unactivated. You can add a key later in Settings → Update & Security → Activation.
5. On the **Ready to install** screen, confirm it says **"Keep personal files and apps"**, then click Install. Leave it alone through the restarts.
6. Check that the proof folder holds every entry since Windows 1.0 and that the 3.0-era user and company names survived. Copy anything missing back from `C:\Windows.old`.
7. Add "Windows 10" to the text file. Snapshot: **Win 10**.

**Afterwards (optional, one at a time):**

- **Guest Additions:** with the VM off, set graphics to VBoxSVGA. Then boot, choose Devices → Insert Guest Additions CD image, run the installer, and reboot. You get screen resizing and a shared clipboard.
- **Network:** turn it back on. Windows Update can move 1607 up to 22H2.
- **Cleanup:** Disk Cleanup → Clean up system files → **Previous Windows installation(s)** removes `C:\Windows.old`. If you did the LSA fix by hand, delete its tasks: `schtasks /delete /tn LsaExport /f` and `schtasks /delete /tn LsaImport /f`.

Microsoft's Media Creation Tool ("Upgrade this PC now") is another route and is the one the video used, but it needs the network on during setup.

## Settings at a glance

Constant at every stage: legacy BIOS, PIIX3 chipset, IDE controller (PIIX4), I/O APIC on, PAE/NX on, USB off.

| Stage | Memory | CPUs | Graphics | Network | Audio | Disk | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| MS-DOS 6.22 | 8 MB | 1 | VBoxVGA 16 MB | Off | SB16 | 2 GB FAT16 | Floppy controller added |
| Windows 1.0–3.11 | 8 MB | 1 | VBoxVGA 16 MB | Off | SB16 | 2 GB | MOUSE.DRV from 2.0 for 1.0 |
| Windows 95 | 32 MB | 1 | VBoxVGA 16 MB | Off | SB16 | 2 GB | Patch setup files; run setup from MS-DOS |
| Windows 98 FE / SE | 64 MB | 1 | VBoxVGA 16 MB | Off | SB16 | 2 GB → FAT32 | Patch setup files; Upgrade discs |
| Windows Me | 128 MB | 1 | VBoxVGA 16 MB | Off | SB16 | 2 GB | Setup folder is WIN9X |
| Windows 2000 | 256 MB | 1 | VBoxVGA 16 MB | Off | SB16 | 50 GB → NTFS | Clone, delete snapshots, resize, GParted (512 MB) |
| Windows XP | 2 GB | 2 | VBoxVGA 64 MB | PCnet-FAST III | SB16 | 50 GB | Switch to ACPI Multiprocessor PC |
| Windows Vista | 3 GB | 2 | VBoxSVGA 128 MB | Intel PRO/1000 MT | Intel HD Audio | 50 GB | Needs XP SP2+; UAC from here |
| Windows 7 | 3 GB | 2 | VBoxSVGA 128 MB | Intel PRO/1000 MT | Intel HD Audio | 50 GB | Needs Vista SP1+ |
| Windows 8 | 3 GB | 2 | VBoxVGA, 3D off | Intel PRO/1000 MT | Intel HD Audio | 50 GB | **LSA fix first**; PAE/NX required |
| Windows 8.1 | 3 GB | 2 | VBoxVGA | Intel PRO/1000 MT | Intel HD Audio | 50 GB | Personal files only; copy proof folder back |
| Windows 10 | 3 GB | 2 | VBoxVGA, then VBoxSVGA | Off during setup | Intel HD Audio | 50 GB | 1607 x86 ISO; Guest Additions afterwards |

## Troubleshooting

| Problem | Cause | Fix |
| --- | --- | --- |
| Windows 8 "keep everything" upgrade hangs on a black screen after the second restart; "personal files only" works | Oversized LSA Policy DACL from the Windows 2000 era | Restore the Windows 7 snapshot, apply the [LSA fix](README.md), rerun setup |
| Windows 8 setup says the CPU isn't supported, or reboots in a loop | PAE/NX off | Power off, tick PAE/NX (System → Processor), or `VBoxManage modifyvm "VM" --pae on` |
| Windows 95/98/Me "Windows protection error" at first boot (for example "While initializing device NDIS") | CPU too fast; setup installed unpatched files | Prevent it by patching the setup files first (option 4). To repair an installed system: Patcher9x floppy, option 1, `patch9x`, Enter, option 2, Y. Still failing: run again and choose 3 |
| 98: "SHELL32.DLL linked to missing export SHLWAPI.DLL", Explorer crashes | Setup was interrupted (usually by the protection error) before the shell and IE setup finished | Don't swap DLLs. Restore the snapshot from before that setup and redo it with patched setup files |
| Windows 95 setup: "found a compressed volume or a disk-cache utility" | Setup started from the Patcher9x floppy's FreeDOS | Boot MS-DOS 6.22 from the hard disk and run setup there (`/is` skips ScanDisk) |
| 98 setup: "This program requires Microsoft Windows" | Started from 98's "Command prompt only" mode | Run 98 setup from inside a working Windows (Start → Run) |
| 98 setup error SU0168 | Full or OEM 98 SE disc used over 98 FE | Use a Retail Upgrade or Second Edition Updates disc |
| `patch9x --cabs-extract` says "cannot create file!" | The path after the bar names a folder | Put a full file path after the bar, ending in the file name (for example `C:\WINDOWS\SYSTEM\SHLWAPI.DLL`) |
| Setup can't find files on the CD during hardware detection | It's looking in a temporary folder | Set "Copy files from" to the patched setup folder on `C:` |
| Windows 95 shutdown screen never powers off | 95 can't power off the VM | Wait until the disk is idle about 30 seconds, then power off from VirtualBox |
| No mouse in Windows 1.0 | 1.0's own mouse driver | Copy MOUSE.DRV from the 2.0 disks onto the 1.0 setup disk |
| Windows won't boot after a settings change | I/O APIC, EFI or the disk controller was changed | Put it back; those three must never change mid-chain |
| Can't resize the disk in VirtualBox | The disk has snapshots | Clone the VM as a backup, delete the snapshots, then resize |
| GParted won't start | Too little memory, or the 64-bit ISO | 512 MB and the i686 ISO |
| XP or 2000 shows only one CPU | Single-processor HAL from the 2000 install | Device Manager → Computer → update driver → ACPI Multiprocessor PC |
| Notepad or Paint can't save the proof file (Vista and later) | User Account Control protects `C:\Windows` | Run Notepad or Paint as administrator, then File → Open with All Files |
| Proof folder missing after 8 → 8.1 | "Keep personal files only" moved it into `C:\Windows.old` | `xcopy C:\Windows.old\Windows\<folder> C:\Windows\<folder> /e /i /h` from an admin prompt |
| Registry Editor says it cannot import `sd.reg` | The file was double-clicked, so it imported as a normal user | Harmless. Open it from Notepad, and import only through the SYSTEM task |
| Need a log file out of the VM | No shared folder without Guest Additions | Clone a test copy, install Guest Additions there, add a shared folder (Devices → Shared Folders, Auto-mount) and copy into it |
| Any upgrade fails with no clear message | Need the real error | Read the end of `C:\$WINDOWS.~BT\Sources\Panther\setuperr.log` (after a rollback, `...\Sources\Rollback\`) |
