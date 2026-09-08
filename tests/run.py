"""Run with Python and lupa installed (pip install lupa)."""
from pathlib import Path
import os
from lupa.lua51 import LuaRuntime
os.chdir(Path(__file__).resolve().parents[1])
LuaRuntime().execute(Path('tests/regression.lua').read_text(encoding='utf-8-sig'))
