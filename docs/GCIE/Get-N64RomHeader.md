---
document type: cmdlet
external help file: GCIE.Core.dll-Help.xml
HelpUri: ''
Locale: en-US
Module Name: GCIE
ms.date: 12/15/2026
PlatyPS schema version: 2024-05-01
title: Get-N64RomHeader
---

# Get-N64RomHeader

## SYNOPSIS

Reads the header of an N64 ROM.

## SYNTAX

### Path (Default)

```
Get-N64RomHeader [-Path] <string[]> [<CommonParameters>]
```

### LiteralPath

```
Get-N64RomHeader -LiteralPath <string[]> [<CommonParameters>]
```

## ALIASES

This cmdlet has no aliases.

## DESCRIPTION

Reads the first 64 bytes of an N64 ROM: game code and region, game name, version, libultra version, clock rate, boot address and check code.

The ROM must be in big-endian byte order (z64). Byte-swapped (v64) and word-swapped (n64) ROMs are rejected with an error.

## EXAMPLES

### Example 1: Show the header of a ROM

```powershell
Get-N64RomHeader TLoZ-OoT-GC-EU.z64
```

Returns the header of the ROM.

### Example 2: Show the game codes of all ROMs in a folder

```powershell
Get-ChildItem *.z64 | Get-N64RomHeader | Select-Object GameCode, GameName
```

Lists game code and name of every ROM.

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

Files from Get-ChildItem.

## OUTPUTS

### N64.RomHeader

The header of the ROM.

## NOTES

Part of GCIE, the GameCube Image Extractor: https://github.com/Spodi/GCIE-PS

## RELATED LINKS

- [Test-N64Rom](Test-N64Rom.md)
