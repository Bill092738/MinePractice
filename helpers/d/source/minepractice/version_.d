// The helper ships with the backend and the UI, so it carries the same
// version. packaging/version.sh checks that all three agree, and the backend
// only uses a helper whose version matches its own.
module minepractice.version_;

enum VERSION = "0.4.0";
