# Module manifest of the PowerShell module GCIE. build.ps1 sets ModuleVersion to the version of the build (-Version, or the
# version from src/Directory.Build.props).
@{
    RootModule           = 'GCIE.Core.dll'
    ModuleVersion        = '0.0.0'
    GUID                 = '6bdb3c35-95e7-483c-8762-df3ee018ca34'
    Author               = 'Spodi'
    Copyright            = 'Copyright (C) 2024-2026 Spodi. MIT License.'
    Description          = 'GameCube Image Extractor: reads uncompressed GameCube disc images (GCM/ISO) and TGC files, extracts files and the embedded N64 ROMs, and verifies N64 ROMs against lists of supported ROMs.'
    PowerShellVersion    = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')
    FormatsToProcess     = @('GCIE.Format.ps1xml')
    CmdletsToExport      = @(
        'Get-GCImage'
        'Get-GCFile'
        'Export-GCFile'
        'Export-GCN64Rom'
        'Get-N64RomHeader'
        'Test-N64Rom'
        'Update-N64RomList'
    )
    FunctionsToExport    = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
    PrivateData          = @{
        PSData = @{
            Tags       = @('GameCube', 'N64', 'TGC', 'ISO', 'ROM')
            LicenseUri = 'https://github.com/Spodi/GCIE/blob/main/LICENSE'
            ProjectUri = 'https://github.com/Spodi/GCIE'
        }
    }
}
