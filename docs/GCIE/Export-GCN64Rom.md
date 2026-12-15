---
document type: cmdlet
external help file: GCIE.Core.dll-Help.xml
HelpUri: ''
Locale: en-US
Module Name: GCIE
ms.date: 12/15/2026
PlatyPS schema version: 2024-05-01
title: Export-GCN64Rom
---

# Export-GCN64Rom

## SYNOPSIS

Extracts the N64 ROMs contained in GameCube releases.

## SYNTAX

### Path (Default)

```
Export-GCN64Rom [-Path] <string[]> [[-Destination] <string>] [-Force] [-WhatIf] [-Confirm]
 [<CommonParameters>]
```

### LiteralPath

```
Export-GCN64Rom [[-Destination] <string>] -LiteralPath <string[]> [-Force] [-WhatIf] [-Confirm]
 [<CommonParameters>]
```

## ALIASES

This cmdlet has no aliases.

## DESCRIPTION

Extracts the N64 ROMs that GameCube releases of Ocarina of Time, Master Quest and Majora's Mask contain, and names them by game and region (for example TLoZ-OoT-GC-EU.z64). The extension depends on the byte order of the ROM (see Export-GCFile). The new names are reported in the verbose output (-Verbose). This is the same as the default extraction of the program GCIE, without the verification.

The written files are returned, so they can be passed to Test-N64Rom. Existing files are skipped with a warning, unless -Force is used. If an image contains none of these ROMs, an error is reported for it.

## EXAMPLES

### Example 1: Extract and verify the ROMs

```powershell
Export-GCN64Rom game.iso -Destination roms | Test-N64Rom
```

Extracts the ROMs to the folder roms and verifies them against the lists of supported ROMs.

### Example 2: Extract the ROMs of several images

```powershell
Get-ChildItem D:\Games -Filter *.iso | Export-GCN64Rom -Destination D:\Roms
```

Extracts the ROMs of all images in the folder. Images without ROMs are reported as errors.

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

Overwrites existing ROMs.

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

### System.String[]

Paths to images or TGC files.

### System.IO.FileInfo

Files from Get-ChildItem.

## OUTPUTS

### System.IO.FileInfo

The written ROMs. Skipped files are not returned.

## NOTES

Part of GCIE, the GameCube Image Extractor: https://github.com/Spodi/GCIE-PS

## RELATED LINKS

- [Test-N64Rom](Test-N64Rom.md)
- [Export-GCFile](Export-GCFile.md)
