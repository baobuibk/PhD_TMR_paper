#!/usr/bin/env python3
"""Launch Libero with the same license/runtime setup as the batch build."""
import os
import subprocess
import sys
from common import environment, tool_home
if __name__=='__main__':
    env=environment()
    if os.environ.get('DISPLAY') and 'QT_QPA_PLATFORM' not in os.environ:env.pop('QT_QPA_PLATFORM',None)
    raise SystemExit(subprocess.call([str(tool_home()/'Designer/bin/libero'),*sys.argv[1:]],env=env))
