---
document type: cmdlet
external help file: GCIE.Core.dll-Help.xml
HelpUri: ''
Locale: en-US
Module Name: GCIE
ms.date: 12/15/2026
PlatyPS schema version: 2024-05-01
title: Update-N64RomList
---

# Update-N64RomList

## SYNOPSIS

Updates the cached lists of supported ROMs.

## SYNTAX

### __AllParameterSets

```
Update-N64RomList [<CommonParameters>]
```

## ALIASES

This cmdlet has no aliases.

## DESCRIPTION

Downloads the lists of supported ROMs from GitHub and saves them in the cache, which Test-N64Rom uses. If a list cannot be downloaded, a warning is shown and the cached list is kept. An error is reported if no list is available at all.

GitHub limits the number of requests. If the limit is reached, GitHub is not asked again until the time it requested has passed. The cached lists are used meanwhile.

## EXAMPLES

### Example 1: Update the lists

```powershell
Update-N64RomList -Verbose
```

Updates the lists and shows details about the download.

## PARAMETERS

### CommonParameters

This cmdlet supports the common parameters: -Debug, -ErrorAction, -ErrorVariable,
-InformationAction, -InformationVariable, -OutBuffer, -OutVariable, -PipelineVariable,
-ProgressAction, -Verbose, -WarningAction, and -WarningVariable. For more information, see
[about_CommonParameters](https://go.microsoft.com/fwlink/?LinkID=113216).

## INPUTS

### None

This cmdlet does not accept pipeline input.

## OUTPUTS

### None

This cmdlet returns no output.

## NOTES

Part of GCIE, the GameCube Image Extractor: https://github.com/Spodi/GCIE-PS

## RELATED LINKS

- [Test-N64Rom](Test-N64Rom.md)
