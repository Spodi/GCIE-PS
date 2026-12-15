---
document type: cmdlet
external help file: GCIE.Core.dll-Help.xml
HelpUri: ''
Locale: en-US
Module Name: GCIE
ms.date: 12/15/2026
PlatyPS schema version: 2024-05-01
title: Export-GCFile
---

# Export-GCFile

## SYNOPSIS

Extracts files from a GameCube disc image.

## SYNTAX

### __AllParameterSets

```
Export-GCFile [-InputObject] <FileEntry[]> [[-Destination] <string>] [-Force] [-PassThru] [-WhatIf]
 [-Confirm] [<CommonParameters>]
```

## ALIASES

This cmdlet has no aliases.

## DESCRIPTION

Writes the files from Get-GCFile below a destination folder. The folder structure of the image is recreated. The contents of a TGC file are written to a folder with the name of the TGC file. A TGC file that is passed in is written as a file.

N64 ROMs (files with the extension .z64, .v64 or .n64) are saved with the extension that the N64 community uses for their byte order: .z64 for big-endian, .v64 for byte-swapped and .n64 for word-swapped ROMs. The ROMs of the GameCube releases are big-endian but named .n64 in the image, so they are saved as .z64. ROMs with an unknown byte order keep their extension. A renamed file is reported in the verbose output (-Verbose). The program GCIE does the same.

Existing files are skipped with a warning. To overwrite them, use -Force. Folders are never overwritten, not even with -Force. If a folder has the same name as a file to be written, the file is skipped with a warning. A file with the same name as a folder to be created is replaced with -Force.

## EXAMPLES

### Example 1: Extract all videos

```powershell
Get-GCFile game.iso -Filter '*.thp' | Export-GCFile -Destination videos
```

Extracts all .thp files to the folder videos, with the folder structure of the image.

### Example 2: Extract a TGC file as a file

```powershell
Get-GCFile game.iso -Filter '*/zelda.tgc' | Export-GCFile -Destination out
```

Writes the TGC file itself, not its contents.

### Example 3: Show what would be extracted

```powershell
Get-GCFile game.iso -Filter '/tgc/*' | Export-GCFile -Destination out -WhatIf
```

Lists the files and their target paths without writing anything.

## PARAMETERS

### -Confirm

Prompts you for confirmation before running the cmdlet.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: ''
SupportsWildcards: false
Aliases:
- cf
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

### -Destination

The output folder. Default: the current PowerShell location. The folder is created if it does not exist.

```yaml
Type: System.String
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 1
  IsRequired: false
  ValueFromPipeline: false
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -Force

Overwrites existing files. Folders are never overwritten.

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

### -InputObject

The files to extract, usually from Get-GCFile.

```yaml
Type: GC.FileEntry[]
DefaultValue: ''
SupportsWildcards: false
Aliases: []
ParameterSets:
- Name: (All)
  Position: 0
  IsRequired: true
  ValueFromPipeline: true
  ValueFromPipelineByPropertyName: false
  ValueFromRemainingArguments: false
DontShow: false
AcceptedValues: []
HelpMessage: ''
```

### -PassThru

Returns the written files.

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

### -WhatIf

Runs the command in a mode that only reports what would happen without performing the actions.

```yaml
Type: System.Management.Automation.SwitchParameter
DefaultValue: ''
SupportsWildcards: false
Aliases:
- wi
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

### CommonParameters

This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable,
-InformationAction, -InformationVariable, -OutBuffer, -OutVariable, -PipelineVariable,
-ProgressAction, -Verbose, -WarningAction, and -WarningVariable. For more information, see
[about_CommonParameters](https://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

### GC.FileEntry

Files from Get-GCFile.

## OUTPUTS

### None

By default, this cmdlet returns no output.

### System.IO.FileInfo

With -PassThru: the written files. Skipped files are not returned.

## NOTES

Part of GCIE, the GameCube Image Extractor: https://github.com/Spodi/GCIE-PS

## RELATED LINKS

- [Get-GCFile](Get-GCFile.md)
- [Export-GCN64Rom](Export-GCN64Rom.md)
