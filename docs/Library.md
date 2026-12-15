# Using GCIE.Core in .NET projects

`GCIE.Core.dll` contains the classes that GCIE and the PowerShell module are based on. It can also be referenced by other .NET programs, for example to read the file system of GameCube images, extract files or verify N64 ROMs.

## Requirements
The library targets .NET Standard 2.0, so it can be used by all .NET implementations that support this standard. It is tested with .NET Framework 4.8 and .NET 10. The library has no dependencies that need to be shipped with it.

The library is a .NET assembly and requires a .NET runtime in the process that loads it. Programs written in other languages (for example C, C++, Rust or Python) cannot load it directly. They can run the program GCIE instead and read its output: `-ListFiles JsonLines` lists the files of an image, and `-JsonLines` returns the results of the verification. Each line is a JSON object. See [Processing the output](../README.md#processing-the-output) in the README.

## Obtaining the library
The library is included in the PowerShell archive (`GCIE-<version>-PowerShell.zip`) on the [releases page](https://github.com/Spodi/GCIE/releases), in the folder `GCIE`. The file `GCIE.Core.xml` next to it contains the documentation comments for IntelliSense. It can also be built from source:
```
dotnet build src/GCIE.Core -c Release
```

## Referencing the library
Copy `GCIE.Core.dll` (and optionally `GCIE.Core.xml`) into the project, for example into a folder `lib`, and add a reference to the project file:
```xml
<ItemGroup>
  <Reference Include="GCIE.Core">
    <HintPath>lib\GCIE.Core.dll</HintPath>
  </Reference>
</ItemGroup>
```
Alternatively, the source files in `src/GCIE.Core` can be compiled into the project directly, as the program GCIE does. In that case, exclude the folder `src/GCIE.Core/PowerShell`, which contains the cmdlets.

The library also contains the cmdlets of the PowerShell module. They reference `System.Management.Automation`, which is only loaded when the cmdlet classes are used. Programs that only use the classes described below do not need PowerShell. Avoid enumerating all types of the assembly (for example with `Assembly.GetTypes()`), as this loads the cmdlet classes as well.

## Namespaces
| Namespace | Content |
|---|---|
| `GC` | GameCube images: `Disc`, `TGC`, `DiscHeader`, `TGCHeader`, the file system entries (`FSEntry`, `FileEntry`, `DirectoryEntry`), `ImageFile`, `KnownRoms` and `FileExporter` |
| `N64` | N64 ROMs: `RomHeader` and `RomByteOrder` |
| `GCIE` | Verification of N64 ROMs (`HashList`, `RomCheckResult`), the interface `ILog` and helper classes such as `AppPaths` |

## Examples

### Listing the files of an image
```csharp
using System;
using System.Linq;
using GC;

if (ImageFile.GetFormat("game.iso") == ImageFormat.GCM)
{
    var disc = new Disc("game.iso");
    Console.WriteLine(disc.Header.GameName);
    foreach (FileEntry file in disc.GetAllEntries().OfType<FileEntry>())
    {
        Console.WriteLine($"{file.FullName} ({file.Size} bytes)");
    }
}
```
`GetAllEntries()` returns all entries, including folders, TGC files and the contents of TGC files. A standalone TGC file is read with `new TGC("file.tgc")` in the same way. If the contents of a TGC file could not be read, its property `LoadError` contains the reason, and the file is still listed.

### Extracting files
`FileEntry.WriteFile` writes a single file. `FileExporter` additionally recreates the folder structure of the image, gives N64 ROMs the extension of their byte order and handles existing files in the same way as GCIE:
```csharp
using (var exporter = new FileExporter("output", false, new ConsoleLog()))
{
    foreach (FileEntry file in disc.GetAllEntries().OfType<FileEntry>())
    {
        // The name of a known ROM (for example TLoZ-OoT-GC-EU.z64), or null for any other file
        string romName = KnownRoms.GetOutputName(file.Name);
        if (romName != null)
        {
            FileInfo written = exporter.Export(file, romName);
        }
    }
}
```
`Export` returns `null` if a file was skipped, for example because it already exists. The reason is reported to the `ILog` as a warning. Other errors are thrown as exceptions.

### Reading the header of an N64 ROM
```csharp
using N64;

RomHeader header = RomHeader.Read("TLoZ-OoT-GC-EU.z64");
Console.WriteLine($"{header.GameCode} {header.GameName}");
```
Only ROMs in big-endian byte order (z64) can be read. `RomHeader.GetByteOrder(path)` determines the byte order of a file.

### Verifying N64 ROMs
```csharp
using GCIE;

var list = new HashList(AppPaths.CacheDirectory, new ConsoleLog());
list.Load(noUpdate: false);
RomCheckResult result = list.Check("TLoZ-OoT-GC-EU.z64", out bool error);
foreach (RomMatch match in result.Matches)
{
    Console.WriteLine(match);
}
```
`Load(false)` downloads the lists of supported ROMs from GitHub if the cached lists are older than one hour. `Load(true)` uses only the cached lists. `AppPaths.CacheDirectory` is the cache folder that GCIE and the PowerShell module use. Any other folder can be used instead.

### Receiving messages
Classes that report messages instead of throwing exceptions take an implementation of `ILog`:
```csharp
using System;
using GCIE;

class ConsoleLog : ILog
{
    public void Info(string message) => Console.WriteLine(message);
    public void Verbose(string message) { }
    public void Warning(string message) => Console.Error.WriteLine("WARNING: " + message);
    public void Error(string message) => Console.Error.WriteLine("ERROR: " + message);
}
```

## Notes
- **Shift-JIS:** Names in GameCube images and N64 headers are encoded in Shift-JIS (code page 932). On .NET Framework, this encoding is always available. On .NET Core and .NET 5 or later, the library registers `CodePagesEncodingProvider` automatically. Trimmed applications should register it themselves at startup, as the trimmer may remove it otherwise:
  ```csharp
  System.Text.Encoding.RegisterProvider(System.Text.CodePagesEncodingProvider.Instance);
  ```
- **Streams:** Constructors and methods that accept a `Stream` do not close it. Overloads that accept a path open the file and close it again.
- **Threads:** The classes are not thread-safe. Use separate instances for each thread.
- **Messages:** Messages of the library are written for the program GCIE and may refer to its parameters (for example `-Force` or `-NoUpdate`).
