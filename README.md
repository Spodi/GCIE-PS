# GameCube Image Extractor (GCIE)
GCIE extracts and lists files in uncompressed GameCube disc images (GCM/ISO) and standalone TGC files. By default, it extracts the Ocarina of Time, Master Quest and Majora's Mask ROMs supported by the Harbour Masters ports. Any other file can be extracted by name, and the complete file system can be listed.

The extracted ROMs are verified against the lists of supported ROMs of Ship of Harkinian and 2 Ship 2 Harkinian. Existing N64 ROMs can be verified in the same way, for example ROMs dumped from a cartridge.

GCIE detects the type of each file from its content. The file extension is not relevant. Compressed image formats (GCZ, CISO, WIA, RVZ) are not supported and must first be converted to ISO with Dolphin.

## Download
The archives are available on the [releases page](https://github.com/Spodi/GCIE/releases).

| System | Archive | Requirements |
|---|---|---|
| Windows 10 and 11 | `GCIE-<version>-win.zip` | None (.NET Framework 4.8 is part of Windows) |
| Linux (x64, Arm64) | `GCIE-<version>-linux-x64.tar.xz`<br>`GCIE-<version>-linux-arm64.tar.xz` | None (.NET is included) |
| macOS (Intel, Apple silicon) | `GCIE-<version>-osx-x64.tar.xz`<br>`GCIE-<version>-osx-arm64.tar.xz` | None (.NET is included) |
| Any | `GCIE-<version>-portable-net10.tar.xz` | [.NET Runtime](https://dotnet.microsoft.com/download) 10 or later |
| PowerShell | `GCIE-<version>-PowerShell.zip` | Windows PowerShell 5.1 or PowerShell 7 |

The portable archive is considerably smaller, but requires an installed .NET Runtime. GCIE is started with the included script (`./GCIE`) or with `dotnet GCIE.dll`.

The PowerShell archive does not contain the program, but the PowerShell module `GCIE` and example scripts (see [PowerShell module](#powershell-module)).

> [!NOTE]
> macOS may block programs downloaded from the internet. In this case, remove the quarantine attribute in the extracted folder:
> ```
> xattr -d com.apple.quarantine GCIE
> ```

## Usage
On Windows, images and ROMs can be dragged onto `GCIE.exe`. Several files can be dragged at once. The extracted files are written to the folder of the dragged files. When dragging onto a shortcut to `GCIE.exe`, they are written to the folder set in the shortcut's "Start in" field instead. For a new shortcut, this is the folder of `GCIE.exe`.

Examples for the command line, run in the program folder:
```
./GCIE game.iso                                  # Extract the supported ROMs
./GCIE game.iso -Destination roms                # Extract the supported ROMs to the folder "roms"
./GCIE game.iso -ListFiles Text                  # Save a list of all files as FileList.txt
./GCIE game.iso -Extract '\.thp$'                # Extract all files matching a regular expression
./GCIE game.iso -Extract 'zlp_f'                 # Extract a file stored inside a TGC file
./GCIE rom.z64                                   # Verify an existing ROM
./GCIE game1.iso game2.iso rom.z64               # Process several files
```
This notation works in PowerShell on all platforms and in the shells of Linux and macOS. In the Windows Command Prompt (cmd), use `.\GCIE` or `GCIE` instead, and double quotes instead of single quotes. If the program folder is in the `PATH`, GCIE can be called by name from any folder.

Output is written to the current folder, or to the folder specified with `-Destination`. Existing files are skipped with a warning. To overwrite them, specify `-Force`. Folders are never overwritten, not even with `-Force`. If a folder has the same name as an output file, the file is skipped with a warning. A file with the same name as an output folder is replaced with `-Force`. This is the case, for example, when a TGC file that was extracted with `-TGCAsFile` is extracted again without it.

The lists of supported ROMs are downloaded from GitHub and cached for one hour in `Hashes.json`. If GitHub is unavailable, the most recently downloaded lists are used. With `-NoUpdate`, GitHub is not contacted. The cache is stored in the user profile:

| System | Cache folder |
|---|---|
| Windows | `%LOCALAPPDATA%\GCIE` |
| Linux | `$XDG_CACHE_HOME/GCIE`, or `~/.cache/GCIE` if `XDG_CACHE_HOME` is not set |
| macOS | `~/Library/Caches/GCIE` |

The environment variable `GCIE_CACHE_DIR` sets a different folder, for example for a portable installation.

## Command line reference
```
GCIE [-FileIn] <file> [<file> ...] [-NoPause] [-NoUpdate] [-JsonLines] [-Force] [-Destination <folder>] [-Verbose]
GCIE [-FileIn] <file> -ListFiles <Text|Json|JsonLines> [-Force] [-Destination <folder>]
GCIE [-FileIn] <file> -Extract <regex> [-NoPause] [-NoUpdate] [-JsonLines] [-TGCAsFile] [-Force] [-Destination <folder>] [-Verbose]
GCIE [-FileIn] <file> -LiteralExtract <path> [<path> ...] [-NoPause] [-NoUpdate] [-JsonLines] [-Force] [-Destination <folder>] [-Verbose]
GCIE -UpdateHashes [-Verbose]
```
Each file is handled according to its content:
- **GameCube disc image or TGC file:** Without `-ListFiles`, `-Extract` or `-LiteralExtract`, the supported ROMs are extracted, named by game and region (for example `TLoZ-OoT-GC-EU.z64`) and verified.
- **N64 ROM:** The ROM is verified. The SHA-1 hash, the N64 header and one `Match` line per list that contains the ROM (port, version of the list and ROM name) are displayed. ROMs are recognized by their first bytes, or by the extensions `.z64`, `.v64` and `.n64`. The N64 header is only displayed for ROMs in big-endian byte order (z64).
- **Any other file:** An error is reported for this file, and GCIE continues with the remaining files.

Parameter names are case-insensitive and may be abbreviated as long as they remain unique (for example `-Dest`). `GCIE -?` displays a short help text.

| Parameter | Description |
|---|---|
| `-FileIn <file> [<file> ...]` | One or more GameCube disc images (uncompressed GCM/ISO), standalone TGC files or N64 ROMs. The parameter name is optional. `-` stands for the paths from standard input (see [Reading paths from standard input](#reading-paths-from-standard-input)). If GCIE is started without any parameters, it prompts for a file. |
| `-Extract <regex>` | Extracts all files whose full path matches the regular expression (case-insensitive). The folder structure of the image is recreated in the output folder. The contents of a TGC file are written to a folder with the name of the TGC file. N64 ROMs receive the extension that is common for their byte order (see [ROM file extensions](#rom-file-extensions)). Accepts a single image only. |
| `-LiteralExtract <path> [<path> ...]` | Extracts the files with exactly these paths in the image, as listed by `-ListFiles` (for example `/tgc/zelda.tgc/zlp_f.n64`). The paths are not interpreted as patterns. Case is ignored, the leading `/` (or `./`) is optional and `\` is accepted as separator. `-` reads the paths from standard input (see [Selecting files with a list](#selecting-files-with-a-list)). Files are extracted in the same way as with `-Extract`. A listed TGC file is extracted as a file, and listed files inside of it are not extracted. Paths that are not found are reported with a warning, together with files of the same name. Accepts a single image only. |
| `-ListFiles <Text\|Json\|JsonLines>` | Lists all files in the image instead of extracting them, including TGC files and their contents. `Text` and `Json` save the list as `FileList.txt` or `FileList.json` in the output folder. `JsonLines` writes one JSON object per file to standard output (see [Processing the output](#processing-the-output)). Accepts a single image only. |
| `-TGCAsFile` | Extracts matching TGC files as files instead of skipping them. Their contents are not extracted. Without this switch, a matching TGC file is skipped and only its contents are matched. TGC files are always read, including nested ones. Only available with `-Extract`. |
| `-Force` | Overwrites existing files. Folders are never overwritten (see [Usage](#usage)). |
| `-Destination <folder>` | Output folder for extracted files and file lists. Default: the current folder. The folder is created if it does not exist. |
| `-NoPause` | Exits without waiting for a key press. Intended for automation. |
| `-NoUpdate` | Uses only the cached lists of supported ROMs, regardless of their age, and does not contact GitHub. Without cached lists, ROMs are still extracted and hashed, but not assigned to a port. |
| `-UpdateHashes` | Only updates the cached lists of supported ROMs, without processing any files. |
| `-JsonLines` | Writes the verification results as JSON Lines to standard output. |
| `-Verbose` | Displays additional diagnostic messages. |

Exit codes:

| Code | Meaning |
|---|---|
| 0 | Completed without errors. Files skipped because they already exist are not considered errors. |
| 1 | None of the files could be processed. For an image, this means that nothing was written, including the case that no matching file was found. With `-UpdateHashes`: no list is available, neither an updated nor a cached one. |
| 2 | Errors occurred, but at least one file was processed (for example, a single file could not be extracted, a ROM could not be verified or one of several files has an unknown format). With `-UpdateHashes`: the lists could not be updated. The cached lists are retained. |

### ROM file extensions
The N64 community uses the file extension to indicate the byte order of a ROM: `.z64` for big-endian, `.v64` for byte-swapped and `.n64` for word-swapped ROMs. The ROMs on the GameCube discs are big-endian but are named `.n64` there. GCIE therefore saves every extracted ROM with the extension that matches its byte order. ROMs with an unknown byte order keep their extension. Each renamed file is reported with a short note.

## Reading paths from standard input
If `-` is specified as a file, GCIE reads the paths from standard input, one per line. Empty lines are ignored, and quotes around a path are removed. This is useful for processing the results of a file search:
```
find ~/roms -name '*.z64' | ./GCIE -                                # Linux, macOS
dir /b /s C:\roms\*.z64 | GCIE -                                    # Windows Command Prompt
(Get-ChildItem C:\roms -Recurse -Filter *.z64).FullName | ./GCIE -  # PowerShell
GCIE - < list.txt                                                   # Paths from a text file
```
The paths from standard input are processed at the position of `-`, so they can be combined with other files (for example `GCIE game.iso - extra.z64`). Standard input is only read if `-` is specified. To process a file that is named `-`, specify it as `./-` or with its full path.

The paths must be complete, or relative to the current folder. In PowerShell, pass `.FullName` as shown, as Windows PowerShell 5.1 may otherwise pass file names without their folder.

Standard input is read as UTF-8 if it is valid UTF-8, otherwise in the encoding of the console. This covers PowerShell 7, the Windows Command Prompt and Linux and macOS. Two cases require attention on Windows:
- Windows PowerShell 5.1 sends only ASCII characters by default. Paths with other characters, such as umlauts, are not found. Set `$OutputEncoding = [System.Text.UTF8Encoding]::new()` beforehand, or pass the files as arguments.
- Text files with paths should be saved as UTF-8. Files saved as "ANSI" are not read correctly if they contain non-ASCII characters.

## Selecting files with a list
`-LiteralExtract -` reads the paths of the files to extract from standard input. Three formats are accepted, detected by the first character:
- One path per line.
- The output of `-ListFiles JsonLines`, one JSON object per line.
- A file list saved with `-ListFiles Json` (`FileList.json`), also one that was shortened by hand.

From JSON, the property `FullName` is used. This makes it possible to select files from a list and extract exactly these:
```
./GCIE game.iso -ListFiles JsonLines | grep thp | ./GCIE game.iso -LiteralExtract -       # Linux, macOS
GCIE game.iso -LiteralExtract - < FileList.json                                           # Windows Command Prompt
./GCIE game.iso -ListFiles JsonLines | Where-Object { $_ -match 'thp' } | ./GCIE game.iso -LiteralExtract -  # PowerShell
```

## Processing the output
With `-ListFiles JsonLines` and `-JsonLines`, standard output contains data only, one JSON object per line. All messages are written to standard error. Non-ASCII characters are escaped (for example `\u30d5`), so that file names are transferred correctly regardless of the console encoding.

Example in PowerShell:
```powershell
$files = ./GCIE game.iso -ListFiles JsonLines | ConvertFrom-Json
$files | Where-Object Size -gt 1MB | Sort-Object Size
```

## PowerShell module
The PowerShell archive contains the module `GCIE` for Windows PowerShell 5.1 and PowerShell 7 on all platforms. It provides the functions of the program as cmdlets that return objects, for use in scripts and pipelines.

To use it, import the folder `GCIE` from the archive, or copy it into one of the folders listed in `$env:PSModulePath` and import it by name:
```powershell
Import-Module ./GCIE
```

| Cmdlet | Description |
|---|---|
| `Get-GCImage` | Reads a disc image or TGC file: header and file system. |
| `Get-GCFile` | Lists the files of an image, including TGC files and their contents. `-Filter` takes a wildcard pattern for the full path. |
| `Export-GCFile` | Extracts files from `Get-GCFile`, with the folder structure of the image. A TGC file that is passed in is written as a file. |
| `Export-GCN64Rom` | Extracts the N64 ROMs contained in GameCube releases and names them by game and region, like the default extraction of GCIE. |
| `Get-N64RomHeader` | Reads the header of an N64 ROM. |
| `Test-N64Rom` | Verifies N64 ROMs against the lists of supported ROMs. |
| `Update-N64RomList` | Updates the cached lists of supported ROMs. |

Paths are resolved relative to the current PowerShell location. The cmdlets accept files from the pipeline, for example from `Get-ChildItem`. `Get-Help` shows a description and examples for every cmdlet (for example `Get-Help Get-GCFile -Full`). The same help is available in the folder [docs/GCIE](docs/GCIE). Examples:
```powershell
Get-GCFile game.iso -Filter '*.thp' | Export-GCFile -Destination videos
Export-GCN64Rom game.iso -Destination roms | Test-N64Rom
Get-ChildItem *.iso | Get-GCFile | Where-Object Size -gt 10MB
```
The folder `examples` in the archive contains complete scripts: extracting and verifying ROMs (`Export-Roms.ps1`), searching several images (`Find-Files.ps1`), saving the file list as CSV (`Export-FileList.ps1`) and verifying all ROMs in a folder (`Test-RomFolder.ps1`).

The classes on which the cmdlets are based (for example `[GC.Disc]` and `[N64.RomHeader]`) can also be used directly. Note that .NET methods resolve relative paths against the working directory of the process, not against the current PowerShell location, so pass full paths there.

The library of the module, `GCIE.Core.dll`, can also be used in other .NET programs (see [Using GCIE.Core in .NET projects](docs/Library.md)).

## Building from source
Requirements: PowerShell 7 and the [.NET 10 SDK](https://dotnet.microsoft.com/download). The PowerShell archive also requires the module `Microsoft.PowerShell.PlatyPS` 1.0 or later, which converts the help in `docs/GCIE` for `Get-Help` (`Install-PSResource Microsoft.PowerShell.PlatyPS`). All archives can be built on any platform. However, the Linux and macOS archives should be built on Linux or macOS, as Windows cannot mark the program as executable.
```
./build.ps1
```
The archives are written to `dist/`. `tests/Test-Build.ps1` tests an archive on the current platform (requires Python 3):
```
./tests/Test-Build.ps1 ./dist/GCIE-<version>-linux-x64.tar.xz
```
The version is taken from `src/Directory.Build.props` and can be overridden with `-Version` (for example `./build.ps1 -Version 26.12.15`).

Every change is built by GitHub Actions, and the archives are tested on Windows, Linux and macOS. Releases are created by pushing a tag of the form `cs-YY.MM.DD`, or `cs-YY.MM.DD.N` for a further release on the same day. The workflow builds and tests all archives with this version and attaches them to a draft release, which is then published manually. Tags of the PowerShell version start with `ps-`.

## PowerShell version
GCIE was originally developed as a PowerShell script (GCIE-PS), which remains available in the following branches:
- **powershell_2025**: the PowerShell script up to release 25.04.04. This version is no longer developed.
- **beta_2026**: the revised PowerShell script on which this C# version is based. This version receives bug fixes and minor improvements only.

The first working C# port, based on an earlier version of the script, was created by xoascf (Amaro): https://github.com/xoascf/GCIE

## AI disclosure
- **powershell_2025** and older branches: written by Spodi without the use of AI.
- **beta_2026**: based on powershell_2025, revised and extended with the assistance of AI (Claude).
- **C# version** (this branch): developed with AI (Claude) as a port of beta_2026. Design decisions, review and testing by Spodi.

For code created without any AI involvement, use the branch powershell_2025.

## License
This project is licensed under the MIT License, see [LICENSE](LICENSE). The Linux and macOS archives (except the portable archive) include the .NET Runtime, which is also licensed under the MIT License. Its license and third-party notices are located in `licenses/dotnet/`.
