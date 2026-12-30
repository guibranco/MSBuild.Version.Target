# MSBuild.Version.Target

[![Wakatime](https://wakatime.com/badge/github/guibranco/MSBuild.Version.Target.svg)](https://wakatime.com/badge/github/guibranco/MSBuild.Version.Target)
[![Build Status](https://ci.appveyor.com/api/projects/status/bfwtumc7xs6sfh0m?svg=true)](https://ci.appveyor.com/project/guibranco/msbuild-version-target)
[![NuGet Version](https://img.shields.io/nuget/v/MSBuild.Version.Target.svg)](https://www.nuget.org/packages/MSBuild.Version.Target/)
[![NuGet Downloads](https://img.shields.io/nuget/dt/MSBuild.Version.Target.svg)](https://www.nuget.org/packages/MSBuild.Version.Target/)
[![CodeFactor](https://www.codefactor.io/repository/github/guibranco/MSBuild.Version.Target/badge)](https://www.codefactor.io/repository/github/guibranco/MSBuild.Version.Target)

🎯⚙️ **MSBuild.Version.Target** is a NuGet package that automates versioning by auto-incrementing the build version for non-release configuration builds.  

It integrates seamlessly with your project by:
- Generating and maintaining a `Version.txt` file for versioning in **Semantic Versioning (SemVer)** format.
- Automatically updating `AssemblyInfo.cs` and `Version.txt` with the incremented version during each build (except for the `Release` configuration).  

---

## 🚀 Features
- **Semantic Versioning (SemVer)** support:
  - Major and minor versions are manually maintained.
  - Build (patch) version is automatically incremented during the build process.
- **Centralized Solution-Level Versioning**:
  - Supports a single `Version.txt` (or `version.txt`) at the solution root (`$(SolutionDir)`) shared across all projects in the solution, incrementing atomically once per solution build (including parallel `/m` builds and mixed project configurations) so every project receives the same version.
  - Updates `Properties/AssemblyInfo.cs` for classic projects and sets generated assembly metadata properties (`Version`, `PackageVersion`, `AssemblyVersion`, `FileVersion`, `InformationalVersion`) for modern SDK-style projects.
  - Remains backwards compatible with per-project `Properties/Version.txt` files (prioritizing a solution-level `Version.txt` when `$(VersionFile)` is unset and both exist).
- Configurable via MSBuild (`$(VersionFile)`).
- Works in CI/CD pipelines or local builds.
  
---

## 📦 Installation

To install the NuGet package, use the following command:  

```ps
Install-Package MSBuild.Version.Target
```

Or visit the [NuGet package page](https://www.nuget.org/packages/MSBuild.Version.Target/) for more details.  

---

## 🛠️ Usage Instructions

1. **Post-installation Setup**:
   Choose either **per-project** or **solution-wide** versioning (when `$(VersionFile)` is not explicitly overridden):
   - **Per-Project Versioning (default)**: After installing the package, locate the `Version.txt` file in the **Properties** folder of your project.
   - **Single Solution-Wide Versioning**: Create a single `Version.txt` (or `version.txt`) file in your solution's root directory (`$(SolutionDir)`). When `$(VersionFile)` is unset and a solution-level file is present, `MSBuild.Version.Target` automatically prioritizes it over project-level `Properties/Version.txt` files and increments it once per solution build so all projects in the solution share the same version.

   Update the file with your current version in the SemVer format:
   ```
   Major.Minor.Patch
   ```
   - **Major** and **Minor**: Managed manually.
   - **Patch**: Automatically incremented for non-`Release` builds.

2. **Configuration Management**:  
   The versioning logic activates during any build configuration **other than `Release`**. Ensure the appropriate configuration is selected:  
   - In Visual Studio, adjust this under **Build > Configuration Manager**.  
   - In CI pipelines or manual builds, specify the configuration explicitly using:  
     ```ps
     MSBuild /p:Configuration=Debug
     ```

3. **Build Process**:  
   During the build, the following updates occur automatically:  
   - `AssemblyInfo.cs`: The assembly version is updated to reflect the new version.  
   - `Version.txt`: The build version is incremented.  

---

## 📋 Example

Here’s a quick example of how the versioning would work:  
- Initial `Version.txt`:  
  ```
  1.0.0
  ```
- After a build with configuration `Debug`:  
  ```
  1.0.1
  ```
- After another `Debug` build:  
  ```
  1.0.2
  ```
- Build with configuration `Release`:  
  - Version remains unchanged.

---

## 🧩 Contributing

Contributions are welcome!  
Feel free to open issues, submit pull requests, or suggest features.  

---

## 📄 License

This project is licensed under the [MIT License](LICENSE).
