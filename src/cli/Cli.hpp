#pragma once

namespace Hesh {

// True when argv[1] is a user-facing subcommand (list, new, open, rm, ...).
bool isCliCommand(int argc, char* argv[]);

// Runs the subcommand against the background service, starting it if needed.
// Never creates a window or initialises Chromium.
int runCli(int argc, char* argv[]);

} // namespace Hesh
