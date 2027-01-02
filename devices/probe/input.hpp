#pragma once

// wreel-probe --input: logs every joystick event for `seconds`, or until one
// control is held for a few seconds. Returns the process exit status.
int run_input_mode(int seconds);
