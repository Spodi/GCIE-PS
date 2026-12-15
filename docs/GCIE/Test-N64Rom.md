---
document type: cmdlet
external help file: GCIE.Core.dll-Help.xml
HelpUri: ''
Locale: en-US
Module Name: GCIE
ms.date: 12/15/2026
PlatyPS schema version: 2024-05-01
title: Test-N64Rom
---

# Test-N64Rom

## SYNOPSIS

Verifies N64 ROMs against lists of supported ROMs.

## SYNTAX

### Path (Default)

```
Test-N64Rom [-Path] <string[]> [-NoUpdate] [<CommonParameters>]
```

### LiteralPath

```
Test-N64Rom -LiteralPath <string[]> [-NoUpdate] [<CommonParameters>]
```

## ALIASES

This cmdlet has no aliases.

## DESCRIPTION

Computes the SHA-1 hash of each ROM and looks it up in the lists of supported ROMs. By default, these are the lists of the Harbour Masters ports Ship of Harkinian (SoH) and 2 Ship 2 Harkinian (2S2H). The N64 header is read for ROMs in big-endian byte order (z64).

The lists are downloaded from GitHub and cached for one hour. If GitHub is unavailable, the most recently downloaded lists are used. The cache is stored in the user profile: %LOCALAPPDATA%\GCIE on Windows, ~/Library/Caches/GCIE on macOS, $XDG_CACHE_HOME/GCIE or ~/.cache/GCIE on Linux. The environment variable GCIE_CACHE_DIR sets a different folder.

The property Matches contains one entry per list that contains the ROM, usually one. It is empty if the ROM is in no list. ListAvailable is false if no list could be loaded at all.

## EXAMPLES

### Example 1: Verify a ROM

```powershell
Test-N64Rom TLoZ-OoT-GC-EU.z64
```

Shows the SHA-1 hash, the N64 header and the lists that contain the ROM.

### Example 2: Find unsupported ROMs

```powershell
Get-ChildItem D:\Roms -Recurse -Include *.z64 | Test-N64Rom | Where-Object { $_.Matches.Count -eq 0 }
```

Returns the ROMs that are in none of the lists.

### Example 3: Verify without contacting GitHub

```powershell
Test-N64Rom *.z64 -NoUpdate
```

Uses only the cached lists.

## PARAMETERS

### -LiteralPath

Like -Path, but wildcard characters such as `[` and `]` are taken literally. Files piped from Get-ChildItem are bound to this parameter.

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: false
Aliases:
- PSPath
- LP
- FullName
ParameterSets:
- Name: LiteralPath
  Position: Named
  IsRequired: true
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: true
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -NoUpdate

Uses only the cached lists of supported ROMs, regardless of their age, and does not contact GitHub. Without cached lists, the ROMs are still hashed, but not matched.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: Named
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Path

One or more N64 ROM files. Wildcards are allowed. Relative paths are resolved against the current PowerShell location.

```yaml
Type: System.String[]
DefaultValue: ''
SupportsWildcards: true
Aliases: []
ParameterSets:
- Name: Path
  Position: 0
  IsRequired: true
  ValueFromPipeline: true
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### CommonParameters

This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable,
-InformationAction, -InformationVariable, -OutBuffer, -OutVariable, -PipelineVariable,
-ProgressAction, -Verbose, -WarningAction, and -WarningVariable. For more information, see
[about_CommonParameters](https://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

### System.String[]

Paths to ROM files.

### System.IO.FileInfo

Files from Get-ChildItem or Export-GCN64Rom.

## OUTPUTS

### GCIE.RomCheckResult

Name, folder, SHA-1 hash, N64 header and the matching lists of one ROM.

## NOTES

Part of GCIE, the GameCube Image Extractor: https://github.com/Spodi/GCIE-PS

## RELATED LINKS

- [Update-N64RomList](Update-N64RomList.md)
- [Export-GCN64Rom](Export-GCN64Rom.md)
