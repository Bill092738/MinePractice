// betterC bootstrapper stub: no GC, no druntime initialisation.
// Skeleton — see docs/D-HELPERS.md (Track 3).
//
// Build: ldc2 -betterC -O2 -of=minepractice-stub main.d
//
// Intended job: locate the real payload relative to this executable
// (AppImage mount, MSI install dir), sanity-check the environment
// (runtime present, data dir writable), spawn the UI, forward its
// exit code. Everything platform-specific is still TODO.
module bootstrapper.main;

import core.stdc.stdio : fprintf, stderr;
import core.stdc.stdlib : EXIT_FAILURE, EXIT_SUCCESS;

extern (C) int main(int argc, char** argv)
{
    // TODO: resolve own executable path (/proc/self/exe on Linux,
    // GetModuleFileNameW on Windows) and derive the payload directory.
    // TODO: check payload exists; print a human-readable error if not.
    // TODO: spawn payload, wait, return its exit code.
    fprintf(stderr, "minepractice-stub: not implemented yet\n");
    return EXIT_FAILURE;
}
