# minepractice

A Minecraft launcher built from the ground up, for fun and for learning.
The name is **mine** (Minecraft, and "my own") + **practice**.

The UI runs on an early alpha of Perspex, the framework that later became
Avalonia. It is vendored on purpose so the whole stack can be read and changed.

## Layout

```
vendor/perspex/   Perspex 0.1.0-alpha2 UI framework (modified; see VENDOR.md)
vendor/nuget/     NuGet packages it depends on
```

## Building

The framework builds with the modern .NET SDK, targeting .NET Framework 4.8, and
runs on Mono with the GTK2/Cairo backend. NuGet restores only from
`vendor/nuget/`, so no network is needed.

Requirements on Arch/Artix:

```sh
sudo pacman -S --needed mono dotnet-sdk gtk2
paru -S gtk-sharp-2   # GTK# 2 bindings, from the AUR
```

Build and run the 2015 sample app:

```sh
dotnet build vendor/perspex/samples/TestApplication/TestApplication.csproj
cd vendor/perspex/samples/TestApplication/bin/Debug/net48
mono TestApplication.exe   # run from this folder: it loads images by relative path
```
