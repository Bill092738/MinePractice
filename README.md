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

Not set up yet. The plan is to convert the old PCL/.NET Framework 4.5 project
files to SDK-style projects that target `net48`, build them with the .NET SDK,
and run them on Mono on Linux.

Requirements on Arch/Artix:

```sh
sudo pacman -S --needed mono dotnet-sdk gtk2
paru -S gtk-sharp-2   # GTK# 2 bindings, from the AUR
```
