"""Execute staged Lua startup with an isolated registration adapter, no commands run."""
from pathlib import Path
import subprocess
ROOT=Path(__file__).resolve().parents[4]
path=ROOT/'hypr/hyprland/execs.lua'
code='''local commands={}
package.preload["hyprland.lib"]=function() return {exec_on_start=function(c) commands[#commands+1]=c end} end
dofile(arg[1])
local managed=0
for _,c in ipairs(commands) do
 assert(not c:find("cliphist store",1,true),"raw clipboard watcher bypasses capture privacy")
 if c:find("ii-clipboard-capture.service",1,true) then managed=managed+1 end
end
assert(managed==1,"expected one service-owned clipboard watcher registration")
print("PASS real Lua startup registers managed clipboard ingress only")
'''
import json
code=code.replace('dofile(arg[1])', 'dofile('+json.dumps(str(path))+')')
result=subprocess.run(['lua','-e',code],capture_output=True,text=True,timeout=5)
print(result.stdout+result.stderr)
raise SystemExit(result.returncode)
