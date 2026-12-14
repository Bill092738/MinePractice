// mp-helper: a small native program the MinePractice backend runs for work
// that suits a compiled language (binary formats, raw sockets). It speaks
// JSON lines on stdin/stdout, like the backend itself, and writes
// diagnostics to stderr. It exits when stdin closes. See helpers/d/README.md.
module app;

import std.stdio : stdin, stdout, writeln;

import minepractice.protocol : handleLine, readyLine;

int main()
{
    writeln(readyLine());
    stdout.flush();

    foreach (line; stdin.byLineCopy)
    {
        // The backend may write \r\n on Windows.
        if (line.length > 0 && line[$ - 1] == '\r')
            line = line[0 .. $ - 1];
        if (line.length == 0)
            continue;
        writeln(handleLine(line));
        stdout.flush();
    }
    return 0;
}
