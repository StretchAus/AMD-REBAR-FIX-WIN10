# AMD-REBAR-FIX-WIN10

AMD's new drivers cut Windows 10 ReBAR by decoupling system-level amdkmpfd files to fix install bugs, ditching optimizations for an aging OS. It's incredibly insulting to be forced onto a worse gaming experience or pushed toward Windows 11 bloatware just for artificial feature locking. Total dick move to hardware owners who have a preference. So here's my fix, this works with full AMD Adrenaline Installs! I personally use this with Hellm's MoreClockTool2 and amd driver only install without adrenaline for a full feature bloatless software but you will have to force it to startup with windows (details at bottom use at your own risk!)

# AMD ReBAR Fix for Windows 10 x64

Extract the entire ZIP and double-click **amd-win10-rebar-fix-run-as-admin.bat**. Keep Setup.ps1 and Driver beside it. Choose **1** for both parts. Approve elevation when prompted.

1. The PCI wizard checks the current adapter and boot filter. If eligible, type INSTALL to request installation via Windows Plug and Play. If a filter is already active or a large BAR exists, it skips driver installation.
2. Review all 11 registry values. Type APPLY to back up and write them, or press Enter to skip. Option 5 lets you choose fewer settings. Do not assume registry changes can fix an incompatible system.
3. Restart after changes. Run the same BAT and choose B to verify the BAR and filter.

P runs only the filter wizard. Option 6 restores the saved registry values after you type RESTORE. It does not uninstall a boot driver. Restore before changing driver slots or applying a second selection. Q quits.

## Registry groups

ReBAR sets the three AMD KMD ReBAR switches to 1. Cache sets ShaderCache to 2. Stutter sets StutterMode to 0. HAGS requests hardware GPU scheduling. MPO sets OverlayTestMode to 5. FastStartup disables hybrid shutdown. GameDVR disables Windows game recording. TDR extends both recovery timeouts to 10 seconds for driver debugging only. For gaming use option 5 to omit TDR.

These are the original tweak targets, not a clone of another PC. The backup is under HKLM/SOFTWARE/AMD-ReBAR-Fix/GpuSettingsV2. No scheduled tasks, automatic reapplication, shell changes or DirectX runtime installation.

The PCI wizard checks the GPU, PCI root, filter service and largest BAR. If the filter is running or a large range is already allocated, leave it alone. A 256 MiB range alone does not prove a missing driver. Check firmware support, Above 4G Decoding and ReBAR first.

## If the wizard offers installation

1. Save your work and have a backup, recovery media and any BitLocker recovery key available. This driver loads at boot.
2. Type **INSTALL** and accept the Windows administrator prompt. The wizard verifies the driver files and requires a new System Restore point. Windows decides whether to bind the driver.
3. Restart Windows and run **PCI-Filter.bat** again. Check that the filter is attached and running and compare the reported range with the card's VRAM.

If installation stops, check System Protection and Windows/INF/setupapi.dev.log. For recovery use System Restore and the pre-install point named AMD-Fix PCI. Never delete a boot driver manually.

## Scope

Bundle with AMD filter 25.10.0.0001 from Adrenalin 26.3.1. Targets Windows 10 x64 builds 19041-19045 with a single supported AMD RX adapter and a matching stock PCI root. An unsupported configuration is skipped. This does not update Radeon graphics software or modify games. Fresh installation has not been hardware-tested.
