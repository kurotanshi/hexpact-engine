"""Pin the engine's Python tests to the demo theme.

Import this before any tool so the project's themes/active setting cannot
change what the tests read. Downstream tests for another theme run in their
own process with HEXPACT_THEME or --theme set to that theme.
"""
import os

os.environ["HEXPACT_THEME"] = "demo"
