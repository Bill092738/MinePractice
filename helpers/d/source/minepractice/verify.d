// Parallel SHA1 verification of downloaded files (assets, libraries)
// before launch. Skeleton — see docs/D-HELPERS.md.
module minepractice.verify;

import std.digest.sha : SHA1, toHexString;
import std.file : read;
import std.json;
import std.parallelism : taskPool;
import std.uni : toLower;

import app : HelperException;

struct FileCheck
{
    string path;
    string expectedSha1; // lower-case hex, as in Mojang's manifests
    bool ok;
    string actualSha1; // empty if the file could not be read
}

/// `verify.files` method: params {files: [{path, sha1}, ...]}.
/// Returns {ok: bool, failed: [{path, expected, actual}, ...]}.
/// TODO: progress events ({stage: "verifying", done, total}) in the
/// existing protocol shape, throttled so the UI is not flooded.
JSONValue verifyFiles(JSONValue params)
{
    FileCheck[] checks;
    foreach (entry; params["files"].array)
        checks ~= FileCheck(entry["path"].str, entry["sha1"].str.toLower());

    foreach (ref check; taskPool.parallel(checks))
    {
        try
        {
            // TODO: stream large files in chunks instead of reading whole.
            auto digest = SHA1();
            digest.put(cast(const(ubyte)[]) read(check.path));
            check.actualSha1 = digest.finish().toHexString().toLower();
            check.ok = check.actualSha1 == check.expectedSha1;
        }
        catch (Exception)
        {
            check.ok = false;
        }
    }

    JSONValue[] failed;
    foreach (check; checks)
        if (!check.ok)
            failed ~= JSONValue([
                "path": JSONValue(check.path),
                "expected": JSONValue(check.expectedSha1),
                "actual": JSONValue(check.actualSha1),
            ]);

    JSONValue result;
    result["ok"] = failed.length == 0;
    result["failed"] = failed;
    return result;
}
