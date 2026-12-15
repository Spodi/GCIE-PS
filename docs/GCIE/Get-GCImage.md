---
document type: cmdlet
external help file: GCIE.Core.dll-Help.xml
HelpUri: ''
Locale: en-US
Module Name: GCIE
ms.date: 12/15/2026
PlatyPS schema version: 2024-05-01
title: Get-GCImage
---

# Get-GCImage

## SYNOPSIS

Reads a GameCube disc image or a standalone TGC file.

## SYNTAX

### Path (Default)

```
Get-GCImage [-Path] <string[]> [<CommonParameters>]
```

### LiteralPath

```
Get-GCImage -LiteralPath <string[]> [<CommonParameters>]
```

## ALIASES

This cmdlet has no aliases.

## DESCRIPTION

Reads the header and the complete file system of a GameCube disc image (uncompressed GCM/ISO) or a standalone TGC file. TGC files inside the image are read, too, also nested ones.

The format is detected from the file content, the file extension is not relevant. Compressed formats (GCZ, CISO, WIA, RVZ) are not supported and must first be converted to ISO with Dolphin. TGC files that cannot be read are reported as warnings and treated as regular files.

To get the files as a flat list, use Get-GCFile.

## EXAMPLES

### Example 1: Show the header of a disc image

```powershell
Get-GCImage game.iso | Select-Object -ExpandProperty Header
```

Returns the disc header with game code, maker code and game name.

### Example 2: Read all images of a folder

```powershell
Get-ChildItem D:\Games -Filter *.iso | Get-GCImage
```

Reads every image in the folder. Images that cannot be read are reported as errors, the others are still returned.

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

One or more GameCube disc images (uncompressed GCM/ISO) or standalone TGC files. Wildcards are allowed. Relative paths are resolved against the current PowerShell location.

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

Paths to images or TGC files.

### System.IO.FileInfo

Files from Get-ChildItem.

## OUTPUTS

### GC.Disc

For a disc image: the disc header and the entries of its file system.

### GC.TGC

For a standalone TGC file: its TGC header and the entries of its file system.

## NOTES

Part of GCIE, the GameCube Image Extractor: https://github.com/Spodi/GCIE-PS

## RELATED LINKS

- [Get-GCFile](Get-GCFile.md)
