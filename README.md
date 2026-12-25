# FCP Backup

Automatic backups of your Final Cut Pro libraries to Google Drive, Dropbox, an external drive or any other folder, while you edit.

*[Magyar leírás](README.hu.md)*

Final Cut Pro cannot open libraries stored in a cloud-synced folder. FCP Backup lets you keep working on your fast local disk and puts a restorable copy, media included, in the folder you choose.

- **Runs with Final Cut Pro.** Backs up every 5 minutes while it is open, and once more after you quit. No timer runs otherwise.
- **Includes your media.** Files that are only linked, such as a sound dragged in from Downloads, are copied in full.
- **Keeps versions.** The latest 12, plus the last one from each of 14 earlier days.
- **Only copies what is new.** Media is copied once, project data only when it changed.
- **Never modifies your libraries.** It only reads them.

## Requirements

- macOS with Final Cut Pro (one-time purchase, Creator Studio or trial)
- [CommandPost](https://commandpost.fcp.cafe), which must be running for backups to happen (check its site for its own requirements)

## Install

1. Download this repository (**Code > Download ZIP**) and unzip it.
2. Open Terminal, type `bash ` (with a space), drag `Install.command` into the window and press Return.
3. Open Final Cut Pro and choose a destination when asked. If macOS asks for access to the folder, allow it.
4. Turn on CommandPost's launch at startup setting.

To update, download the new version and run the installer again. To remove it, run `Uninstall.command` the same way. Your backups are kept.

## Use

An **FCP** menu is shown in the menu bar while Final Cut Pro is open:

| Icon | Meaning |
|---|---|
| ✓ | Everything is fine |
| ↻ | Backing up or restoring |
| ⏸ | Automatic backup is turned off |
| ⚠︎ | No destination is set, or the last backup had a problem. Choose **Open Log** for details |

The menu lets you back up now, pause, change the interval and the destination, and restore.

The first backup copies all media, so it can take long. With a cloud folder, the media may temporarily use the same amount of space again on your Mac until it is uploaded.

## Restore

1. Choose **Restore a Backup…** and, if several libraries are backed up, the library. The folder with its backups opens, pick a `.tar.gz` file. The name is the date and time of the backup.
2. Pick a local folder that is not synced to a cloud.
3. When it is done, the restored library is shown in the Finder. Existing libraries are never overwritten.

If you are only testing a restored library, turn off **Back Up Automatically** before opening it. Otherwise it is backed up as a separate library, with all its media.

**Try a restore once after installing.** A backup is only proven when it has been restored.

Without CommandPost, restore from the Terminal:

```bash
bash plugin/fcp-backup/backup.sh restore "/path/to/backup.tar.gz" "$HOME/Downloads"
```

## What is not backed up

- Render files, proxies and optimized video. Final Cut Pro can create these again. Until then, a restored library may show a yellow warning icon.
- Plug-ins, fonts and Motion templates.
- Media kept in an external storage location outside the library that the library does not link to.

Media you delete from a library stays in the backup, so older versions can still be restored. Delete it by hand if you need the space.

## How it works

`init.lua` is a CommandPost plugin that watches Final Cut Pro and shows the menu. `backup.sh` does the work:

- Databases are copied with SQLite's backup function and checked, so a backup made while editing is consistent. If Final Cut Pro has locked a database, that round is skipped.
- Media is compared by size. Files that are still being written are left for the next round.
- At least 10 GB is always left free on the Mac.

Libraries in `~/Movies` and all libraries open in Final Cut Pro are backed up. The log is at `~/Library/Logs/fcp-backup.log`. The number of versions and the free space limit are at the top of `backup.sh`.

## Development

```bash
bash tests/test_backup.sh
lua tests/test_plugin.lua
```

The tests use a made-up library and a simulated CommandPost. GitHub Actions runs them on macOS on every push.

## License

[MIT](LICENSE). Provided without warranty: keep a second backup of anything important. Not affiliated with Apple or CommandPost.
